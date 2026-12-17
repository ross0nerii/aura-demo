import { readFile } from 'node:fs/promises';
import { AztecAddress } from '@aztec-labs/aztec.js/addresses';
import { loadContractArtifact } from '@aztec-labs/aztec.js/abi';
import { getContractClassFromArtifact } from '@aztec-labs/aztec.js/contracts';
import { createAztecNodeClient } from '@aztec-labs/aztec.js/node';
import { TxHash } from '@aztec-labs/aztec.js/tx';
import { assertTestnet, config } from './src/sponsor.mjs';

const [address, tx, artifactPath] = process.argv.slice(2);
const node = createAztecNodeClient(config.nodeUrl);
assertTestnet(await node.getNodeInfo());
const receipt = await node.getTxReceipt(TxHash.fromString(tx));
if (!receipt || !['checkpointed','proven','finalized'].includes(receipt.status) || receipt.executionResult !== 'success') {
  throw new Error('Existing deployment has no successful checkpointed receipt.');
}
const artifact = loadContractArtifact(JSON.parse(await readFile(artifactPath, 'utf8')));
const expected = String((await getContractClassFromArtifact(artifact)).id);
const instance = await node.getContract(AztecAddress.fromStringUnsafe(address));
if (!instance || String(instance.currentContractClassId) !== expected ||
    !(await node.getContractClass(instance.currentContractClassId))) {
  throw new Error('Existing market is missing or does not match the compiled AURA contract.');
}
console.log(JSON.stringify({ address, tx, status: receipt.status, block: receipt.blockNumber, classId: expected }));
