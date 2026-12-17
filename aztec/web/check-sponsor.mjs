import { createAztecNodeClient } from '@aztec-labs/aztec.js/node';
import { getContractClassFromArtifact } from '@aztec-labs/aztec.js/contracts';
import { getFeeJuiceBalance } from '@aztec-labs/aztec.js/utils';
import { assertTestnet, config, getVerifiedSponsor, sponsorAddress, sponsorArtifact } from './src/sponsor.mjs';

const node = createAztecNodeClient(config.nodeUrl);
assertTestnet(await node.getNodeInfo());
await getVerifiedSponsor(node);
const artifactClass = String((await getContractClassFromArtifact(sponsorArtifact)).id);
if (artifactClass !== config.classId) throw new Error('Local sponsor artifact does not match the on-chain class.');
const balance = await getFeeJuiceBalance(sponsorAddress, node);
if (balance < 100n * 10n ** 18n) throw new Error('Testnet sponsor has less than the release reserve of 100 Fee Juice; no transaction was sent.');
console.log(JSON.stringify({ address: config.address, classId: artifactClass, balance: String(balance) }));
