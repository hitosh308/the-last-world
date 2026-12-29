import assert from 'node:assert/strict';

export async function prepareProtoEncounter(page, roll, seed) {
  const result = await page.evaluate(values => {
    window.protoVerificationRoute(JSON.stringify(values));
    return JSON.parse(window.protoVerificationResult);
  }, { roll, seed });
  assert.equal(result.ready, true, `The fixture needs active exploration: ${JSON.stringify(result)}`);
}

export function observeProtoBattle(page) {
  return page.evaluate(() => {
    window.vslContractObserve();
    return JSON.parse(window.vslContractFrame).proto_battle;
  });
}
