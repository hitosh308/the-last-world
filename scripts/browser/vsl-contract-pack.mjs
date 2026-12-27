import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile, readdir, stat, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const licensePath = "assets/fonts/OFL-NotoSansJP.txt";
const fontPath = "src/view/vsl/ui/common/fonts/NotoSansJP.woff2";
const commonScripts = [
    "src/view/vsl/ui/common/horizon_theme",
    "src/view/vsl/ui/common/horizon_components",
    "src/view/vsl/ui/common/horizon_confirmation",
    "src/view/vsl/ui/common/horizon_personal_shell",
    "src/game/vsl/ui/common/horizon_navigation",
];

function remappedResource(pack, metadataPath) {
    const path = pack.get(metadataPath)?.toString().match(/^path="res:\/\/([^"]+)"$/m)?.[1];
    assert.ok(path && pack.get(path)?.length, `Missing packed resource referenced by ${metadataPath}`);
    return path;
}

export async function verifyPublisher(pack) {
    const rightsPath = "assets/publisher/RIGHTS.json";
    const logoPath = "assets/publisher/lateed-games-navy.png";
    const rights = await readFile(new URL("../../" + rightsPath, import.meta.url));
    assert.deepEqual(pack.get(rightsPath), rights, "The release PCK contains the publisher rights record");
    const [record] = JSON.parse(rights).records;
    assert.equal(record.repo_path, logoPath);
    const logo = await readFile(new URL("../../" + logoPath, import.meta.url));
    assert.equal(createHash("sha256").update(logo).digest("hex"), record.sha256, "The publisher PNG matches its approved hash");

    const resource = remappedResource(pack, logoPath + ".import");
    return { source: logoPath, sha256: record.sha256, resource, textureBytes: pack.get(resource).length, rights: rightsPath };
}

export async function verifyHarbor(pack) {
    const prefix = "assets/vsl/astera/harbor_illustration/";
    const registryPath = prefix + "registry.json";
    const rightsPath = prefix + "RIGHTS.json";
    const registry = await readFile(new URL("../../" + registryPath, import.meta.url));
    const rights = await readFile(new URL("../../" + rightsPath, import.meta.url));
    assert.deepEqual(pack.get(registryPath), registry, "The harbor pack contains its drawing registry");
    assert.deepEqual(pack.get(rightsPath), rights, "The harbor pack contains its rights record");
    const expected = [registryPath, rightsPath];
    const assets = JSON.parse(registry).assets;
    const records = new Map(JSON.parse(rights).records.map((record) => [record.id, record]));
    for (const { res_path, rights_ref, sha256 } of assets) {
        const path = res_path.replace(/^res:\/\//, "");
        const record = records.get(rights_ref);
        assert.equal(record?.path, path, "The rights record names the packed harbor texture");
        assert.equal(record?.sha256, sha256, "The rights record identifies the source texture");
        const source = await readFile(new URL("../../" + path, import.meta.url));
        assert.equal(createHash("sha256").update(source).digest("hex"), sha256);
        const metadata = path + ".import";
        remappedResource(pack, metadata);
        expected.push(metadata);
        if (pack.has(path)) {
            assert.deepEqual(pack.get(path), source);
            expected.push(path);
        }
    }
    for (const name of ["layout.json", "animation.json"]) {
        if (assets.length === 0) break;
        const path = prefix + name;
        assert.deepEqual(pack.get(path), await readFile(new URL("../../" + path, import.meta.url)));
        expected.push(path);
    }
    assert.deepEqual([...pack.keys()].filter((name) => name.startsWith(prefix)).sort(), expected.sort(),
        "The harbor pack contains only the registered resources and rendering configuration");
    assert.deepEqual([...pack.keys()].filter((name) =>
        /(?:private_r00[23]|candidate_payload|source_reference|visual_fixture_r003|candidate_manifest_r003)(?:[./]|$)/i.test(name)),
        [], "The pack excludes private harbor source material");
    return { textures: assets.length, rights: rightsPath };
}


export async function verifyRelease(build) {
    const site = join(build, "web");
    const packPath = join(site, "index.pck");
    const pack = await readPck(packPath);
    assert.deepEqual(
        [...pack.keys()].filter((path) => path.includes("horizon_demo") || path.startsWith("tests/vsl/")),
        [], "The release PCK excludes the HORIZON demo, VSL fixtures and test observer",
    );

    const publisher = await verifyPublisher(pack);
    const harbor = await verifyHarbor(pack);
    const components = Object.fromEntries(commonScripts.map((path) => {
        const remap = path + ".gd.remap";
        return [remap, remappedResource(pack, remap)];
    }));
    const fontImport = fontPath + ".import";
    const fontResource = remappedResource(pack, fontImport);
    const license = await readFile(new URL("../../" + licensePath, import.meta.url));
    assert.deepEqual(pack.get(licensePath), license, "The release PCK contains the approved OFL");
    assert.deepEqual(await readFile(join(site, "OFL-NotoSansJP.txt")), license,
        "The release directory contains the approved OFL");

    let siteBytes = 0;
    for (const file of await readdir(site, { withFileTypes: true })) {
        if (file.isFile()) siteBytes += (await stat(join(site, file.name))).size;
    }
    const fontDataBytes = pack.get(fontResource).length;
    const fontImportBytes = pack.get(fontImport).length;
    return {
        pack,
        report: {
            pckBytes: (await stat(packPath)).size,
            siteBytes,
            packedFiles: pack.size,
            prohibitedEntries: [],
            components,
            publisher,
            harbor,
            font: {
                source: fontPath,
                resource: fontResource,
                sourceBytes: (await stat(new URL("../../" + fontPath, import.meta.url))).size,
                fontDataBytes,
                fontImportBytes,
                packedPayloadBytes: fontDataBytes + fontImportBytes,
            },
            license: { pck: licensePath, sidecar: "OFL-NotoSansJP.txt", bytes: license.length },
        },
    };
}

// Godot 4.8 Web exports use PCK v4 with a plain, end-of-file directory.
export async function readPck(path) {
    const pack = await readFile(path);
    assert.equal(pack.toString("ascii", 0, 4), "GDPC");
    assert.equal(pack.readUInt32LE(4), 4);
    const fileBase = Number(pack.readBigUInt64LE(24));
    let cursor = Number(pack.readBigUInt64LE(32));
    const count = pack.readUInt32LE(cursor);
    cursor += 4;
    const files = new Map();
    for (let i = 0; i < count; i += 1) {
        const length = pack.readUInt32LE(cursor);
        cursor += 4;
        const path = pack.toString("utf8", cursor, cursor + length).replace(/\0+$/, "").replace(/^res:\/\//, "");
        cursor += length;
        const offset = fileBase + Number(pack.readBigUInt64LE(cursor));
        const size = Number(pack.readBigUInt64LE(cursor + 8));
        assert.ok(offset + size <= pack.length, "PCK entry is in bounds");
        cursor += 36; // Offset, size, digest and flags.
        files.set(path, pack.subarray(offset, offset + size));
    }
    return files;
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
    const build = fileURLToPath(new URL("../../build/", import.meta.url));
    const { report } = await verifyRelease(build);
    const output = JSON.stringify(report, null, 2) + "\n";
    await writeFile(join(build, "web-pck-report.json"), output);
    console.log(output.trimEnd());
}
