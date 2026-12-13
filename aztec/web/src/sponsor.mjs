import { AztecAddress } from '@aztec-labs/aztec.js/addresses';
import { loadContractArtifact } from '@aztec-labs/aztec.js/abi';
import raw from 'aura-testnet-sponsor-artifact/artifacts/sponsored_fpc_contract-SponsoredFPC' with { type: 'json' };
import config from './sponsor.json' with { type: 'json' };

export { config };
export const sponsorArtifact = loadContractArtifact(raw);
export const sponsorAddress = AztecAddress.fromStringUnsafe(config.address);

export function assertTestnet(info) {
  const l1 = info.l1ContractAddresses ?? {};
  if (Number(info.l1ChainId) !== config.chainId ||
      Number(info.rollupVersion) !== config.rollupVersion ||
      info.nodeVersion !== config.nodeVersion ||
      String(l1.rollupAddress ?? l1.rollup).toLowerCase() !== config.rollupAddress) {
    throw new Error('Wrong Aztec testnet or unsupported protocol. Transactions disabled.');
  }
}

export async function getVerifiedSponsor(node) {
  const instance = await node.getContract(sponsorAddress);
  if (!instance || String(instance.currentContractClassId) !== config.classId ||
      !(await node.getContractClass(instance.currentContractClassId))) {
    throw new Error('The configured testnet fee sponsor is not registered with the expected class.');
  }
  return instance;
}
