import './style.css';
import { WalletManager } from '@aztec-labs/wallet-sdk/manager';
import { hashToEmoji } from '@aztec-labs/wallet-sdk/crypto';
import { createAztecNodeClient } from '@aztec-labs/aztec.js/node';
import { Fr } from '@aztec-labs/aztec.js/fields';
import { AztecAddress } from '@aztec-labs/aztec.js/addresses';
import { Contract, getContractInstanceFromInstantiationParams } from '@aztec-labs/aztec.js/contracts';
import { loadContractArtifact } from '@aztec-labs/aztec.js/abi';
import { SponsoredFeePaymentMethod } from '@aztec-labs/aztec.js/fee';
import { SponsoredFPCContractArtifact } from '@aztec-labs/noir-contracts.js/SponsoredFPC';
const APP = 'AURA';
const NODE_URL = 'https://aztec-testnet.drpc.org';
const node = createAztecNodeClient(NODE_URL);
const el = id => document.getElementById(id);
let marketAddress, artifact, marketInstance, fpc, wallet, account, contract, session, pending, network, busy = false;
const status = s => el('status').textContent = String(s);
const error = e => status(e instanceof Error ? e.message : String(e));
const toggle = () => document.querySelectorAll('[data-action]').forEach(b=>b.disabled=busy||!contract);
async function checkedNode(){
  const info=await node.getNodeInfo();
  if(Number(info.l1ChainId)!==11155111 || !String(info.nodeVersion).startsWith('6.') || String(info.l1ContractAddresses.rollupAddress).toLowerCase()!=='0x1f435a7f2da358caf887a470faeee7d5d5f4efba') throw Error('Wrong network or unsupported protocol. Testnet v6 only.');
  if(network && (String(info.rollupVersion)!==String(network.rollupVersion)||String(info.l1ContractAddresses.rollupAddress)!==String(network.l1ContractAddresses.rollupAddress))) throw Error('Testnet rollup changed. Reload and verify deployment.');
  return info;
}
async function initialize(){
  const cfgRes=await fetch(new URL('./market.json',document.baseURI));
  if(!cfgRes.ok) throw Error('No verified testnet market deployment configured. Transactions disabled.');
  const cfg=await cfgRes.json();
  if(cfg.network!=='aztec-testnet'||!/^0x[0-9a-f]{64}$/i.test(cfg.address)) throw Error('Invalid testnet market configuration.');
  network=await checkedNode();
  if(String(cfg.rollupVersion)!==String(network.rollupVersion)) throw Error('Deployment is for a different rollup.');
  marketAddress=AztecAddress.fromString(cfg.address);
  const a=await fetch(new URL('./aura-artifact.json',document.baseURI));
  if(!a.ok) throw Error('Compiled artifact missing.');
  artifact=loadContractArtifact(await a.json());
  marketInstance=await node.getContract(marketAddress);
  if(!marketInstance) throw Error('Configured market does not exist on testnet.');
  fpc=await getContractInstanceFromInstantiationParams(SponsoredFPCContractArtifact,{salt:new Fr(0)});
  el('market').textContent='Testnet contract: '+marketAddress.toString();
  el('discover').disabled=false;
  status('Market found on Aztec testnet. Connect a compatible v6.1 wallet.');
}
function clear(){
  session?.cancel(); pending?.cancel(); session=undefined;pending=undefined;wallet=undefined;account=undefined;contract=undefined;
  el('verify').hidden=true;el('wallets').replaceChildren();el('disconnect').hidden=true;el('discover').disabled=!marketInstance;
  el('account').textContent=''; ['collateralBalance','usdBalance','pool','price'].forEach(id=>el(id).textContent='—');
  el('position').textContent='No position loaded.';el('tx').textContent='';toggle();
}
async function discover(){
  await checkedNode();
  session?.cancel();el('wallets').replaceChildren();status('Open your Aztec wallet extension and approve discovery.');
  const found=new Set();
  session=WalletManager.configure({extensions:{enabled:true}}).getAvailableWallets({chainInfo:{chainId:new Fr(network.l1ChainId),version:new Fr(network.rollupVersion)},appId:APP,onWalletDiscovered:p=>{
    if(found.has(p.id))return;found.add(p.id);const b=document.createElement('button');b.textContent=p.name;b.onclick=()=>begin(p).catch(error);el('wallets').append(b);
  }});
  await session.done;if(!found.size&&!wallet)status('No wallets discovered. Open your compatible extension and retry.');
}
async function begin(provider){
  session?.cancel();pending?.cancel();pending=await provider.establishSecureChannel(APP);
  el('emojis').textContent=hashToEmoji(pending.verificationHash);el('verify').hidden=false;
  el('wallets').replaceChildren();status('Compare the verification emojis.');
  el('confirm').onclick=()=>connect(provider).catch(e=>{clear();error(e);});
}
async function connect(provider){
  if(!pending)throw Error('No pending connection');
  const p=pending;pending=undefined;el('verify').hidden=true;wallet=await p.confirm();
  const functions=['faucet','supply_liquidity','open_position','close_position'];
  const transactionScope=[...functions.map(fn=>({contract:marketAddress,function:fn})),{contract:fpc.address,function:'sponsor_unconditionally'}];
  const utilities=['collateral_balance_of','usd_balance_of','my_position_id'].map(fn=>({contract:marketAddress,function:fn}));
  const reads=['get_pool_liquidity','get_price','get_position'].map(fn=>({contract:marketAddress,function:fn}));
  const grant=await wallet.requestCapabilities({version:'1.0',metadata:{name:APP,version:'0.1.0',description:'Aztec testnet demo lending',url:location.origin},capabilities:[{type:'accounts',canGet:true},{type:'contracts',contracts:[marketAddress,fpc.address],canRegister:true,canGetMetadata:true},{type:'simulation',transactions:{scope:[...reads,...transactionScope]},utilities:{scope:utilities}},{type:'transaction',scope:transactionScope}]});
  const accounts=grant.granted.find(x=>x.type==='accounts')?.accounts??[];
  if(!accounts.length || !['contracts','simulation','transaction'].every(t=>grant.granted.some(x=>x.type===t)))throw Error('Required wallet permissions were not granted.');
  account=accounts[0].item;
  await wallet.registerContract(marketInstance,artifact);
  await wallet.registerContract(fpc,SponsoredFPCContractArtifact);
  contract=Contract.at(marketAddress,artifact,wallet);
  provider.onDisconnect?.(()=>{clear();status('Wallet disconnected.');});
  el('account').textContent='Account: '+account.toString();el('disconnect').hidden=false;el('discover').disabled=true;
  toggle();status('Wallet connected.');await refresh();
}
const amount=(id,max=1000000000000n)=>{const s=el(id).value;if(!/^\d+$/.test(s))throw Error('Enter a whole positive amount.');const n=BigInt(s);if(n<1n||n>max)throw Error('Amount outside allowed range.');return n;};
const number=()=>new Fr(amount('number',(1n<<128n)-1n));
const opts=()=>({from:account,fee:{paymentMethod:new SponsoredFeePaymentMethod(fpc.address)}});
async function read(name,...args){const result=await contract.methods[name](...args).simulate(opts());return result.result;}
async function refresh(){if(!contract)return;for(const [id,fn,args] of [['collateralBalance','collateral_balance_of',[account]],['usdBalance','usd_balance_of',[account]],['pool','get_pool_liquidity',[]],['price','get_price',[]]])el(id).textContent=String(await read(fn,...args));}
async function findPosition(){const id=await read('my_position_id',account,number());const vals=await read('get_position',id);el('position').textContent='Collateral: '+vals[0]+' cAURA · Debt: '+vals[1]+' aUSD · Tier: '+['Bronze','Silver','Gold'][Number(vals[2])];return vals;}
async function send(name,...args){
  await checkedNode();
  const accounts=await wallet.getAccounts();
  if(!accounts.some(x=>String(x.item)===String(account)))throw Error('Account changed. Reconnect wallet.');
  status('Review the transaction in your wallet. Testnet only.');
  const {receipt}=await contract.methods[name](...args).send(opts());
  el('tx').textContent='Transaction: '+receipt.txHash.toString();
  status('Transaction included. Check the explorer for finality.');
}
async function run(fn){if(!contract||busy)return;busy=true;toggle();try{await fn();}catch(e){error(e);}finally{busy=false;toggle();}}
el('discover').onclick=()=>discover().catch(error);el('cancel').onclick=()=>{clear();status('Connection cancelled.');};
el('disconnect').onclick=async()=>{try{await wallet?.disconnect?.();}finally{clear();status('Disconnected.');}};
el('faucet').onclick=()=>run(async()=>{await send('faucet');await refresh();});
el('supply').onclick=()=>run(async()=>{await send('supply_liquidity',amount('supplyAmount'));await refresh();});
el('open').onclick=()=>run(async()=>{await send('open_position',amount('collateral'),amount('borrow'),BigInt(el('tier').value),number());await refresh();await findPosition();});
el('lookup').onclick=()=>run(findPosition);
el('close').onclick=()=>run(async()=>{const n=number();const vals=await findPosition();if(BigInt(vals[1])===0n)throw Error('No active position.');await send('close_position',n,vals[0],vals[1]);await refresh();await findPosition();});
el('refresh').onclick=()=>run(refresh);
function quote(){try{const b=amount('borrow');const t=Number(el('tier').value);const debt=b+(b*BigInt([15,10,5][t])+99n)/100n;el('quote').textContent='Total debt: '+debt+' aUSD · Minimum collateral value: '+[130,150,180][t]+'% of debt.';}catch{el('quote').textContent='Enter a valid amount.';}}
['borrow','tier','collateral'].forEach(id=>el(id).addEventListener('input',quote));quote();initialize().catch(error);
