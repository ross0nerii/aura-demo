// Experimental demo only; not compiled or audited.
// Based on the supplied Claude draft and Aztec skill B2 key-and-counter pattern.
use aztec::macros::aztec;

pub global POSITION_ID_SEPARATOR: u32 = 0x41555241;
pub global MAX_AMOUNT: u128 = 1000000000000;
pub global FAUCET_AMOUNT: u128 = 1000;

fn fee_percent(tier: u128) -> u128 {
    if tier == 2 { 5 } else if tier == 1 { 10 } else { 15 }
}
fn min_ratio_percent(tier: u128) -> u128 {
    if tier == 2 { 180 } else if tier == 1 { 150 } else { 130 }
}
fn liquidation_ratio_percent(tier: u128) -> u128 {
    if tier == 2 { 140 } else if tier == 1 { 120 } else { 110 }
}


#[aztec]
pub contract AuraLending {
    use aztec::{
        macros::{functions::{external, initializer, only_self, view}, storage::storage},
        messages::delivery::MessageDelivery,
        protocol::{address::AztecAddress, hash::poseidon2_hash_with_separator},
        keys::getters::{get_public_keys, get_nhk_app},
        state_vars::{Map, Owned, PublicImmutable, PublicMutable},
    };
    use balance_set::BalanceSet;
    use crate::{POSITION_ID_SEPARATOR, MAX_AMOUNT, FAUCET_AMOUNT, fee_percent, min_ratio_percent, liquidation_ratio_percent};

    #[storage]
    struct Storage<Context> {
        admin: PublicImmutable<AztecAddress, Context>,
        collateral_balances: Owned<BalanceSet<Context>, Context>,
        usd_balances: Owned<BalanceSet<Context>, Context>,
        pool_liquidity: PublicMutable<u128, Context>,
        price_usd_per_collateral: PublicMutable<u128, Context>,
        position_used: Map<Field, PublicMutable<bool, Context>, Context>,
        position_collateral: Map<Field, PublicMutable<u128, Context>, Context>,
        position_debt: Map<Field, PublicMutable<u128, Context>, Context>,
        position_tier: Map<Field, PublicMutable<u128, Context>, Context>,
    }

    #[external("public")]
    #[initializer]
    fn constructor(admin: AztecAddress, initial_price: u128) {
        assert((initial_price > 0) & (initial_price <= MAX_AMOUNT), "invalid price");
        self.storage.admin.initialize(admin);
        self.storage.price_usd_per_collateral.write(initial_price);
    }

    #[external("public")]
    fn set_price(new_price: u128) {
        assert(self.msg_sender() == self.storage.admin.read(), "only admin");
        assert((new_price > 0) & (new_price <= MAX_AMOUNT), "invalid price");
        self.storage.price_usd_per_collateral.write(new_price);
    }

    // Unrestricted minting of worthless internal demo units. Never use with real assets.
    #[external("private")]
    fn faucet() {
        let me = self.msg_sender();
        self.storage.collateral_balances.at(me).add(FAUCET_AMOUNT)
            .deliver(MessageDelivery::onchain_unconstrained());
        self.storage.usd_balances.at(me).add(FAUCET_AMOUNT)
            .deliver(MessageDelivery::onchain_unconstrained());
    }

    // Irrevocable demo contribution; no LP shares or withdrawal rights.
    #[external("private")]
    fn supply_liquidity(amount: u128) {
        assert((amount > 0) & (amount <= MAX_AMOUNT), "invalid amount");
        let me = self.msg_sender();
        self.storage.usd_balances.at(me).sub(amount)
            .deliver(MessageDelivery::onchain_unconstrained());
        self.enqueue_self._add_liquidity(amount);
    }

    #[external("public")]
    #[only_self]
    fn _add_liquidity(amount: u128) {
        let p = self.storage.pool_liquidity.read();
        self.storage.pool_liquidity.write(p + amount);
    }

    #[external("private")]
    fn open_position(collateral: u128, borrow: u128, tier: u128, position_number: Field) {
        assert(tier <= 2, "bad tier");
        assert((borrow > 0) & (borrow <= MAX_AMOUNT), "invalid borrow");
        assert((collateral > 0) & (collateral <= MAX_AMOUNT), "invalid collateral");
        let me = self.msg_sender();
        let nhk_app = self.context.request_nhk_app(get_public_keys(me).npk_m_hash);
        let id = poseidon2_hash_with_separator([nhk_app, position_number], POSITION_ID_SEPARATOR);
        // Flat fee rounded up to avoid zero-fee loans caused by integer truncation.
        let debt = borrow + (borrow * fee_percent(tier) + 99) / 100;
        self.storage.collateral_balances.at(me).sub(collateral)
            .deliver(MessageDelivery::onchain_unconstrained());
        self.storage.usd_balances.at(me).add(borrow)
            .deliver(MessageDelivery::onchain_unconstrained());
        self.enqueue_self._open(id, collateral, borrow, debt, tier);
    }

    #[external("public")]
    #[only_self]
    fn _open(id: Field, collateral: u128, borrow: u128, debt: u128, tier: u128) {
        assert(!self.storage.position_used.at(id).read(), "position id already used");
        let price = self.storage.price_usd_per_collateral.read();
        assert(collateral * price * 100 >= debt * min_ratio_percent(tier), "not enough collateral");
        let pool = self.storage.pool_liquidity.read();
        assert(pool >= borrow, "pool too small");
        self.storage.pool_liquidity.write(pool - borrow);
        self.storage.position_used.at(id).write(true);
        self.storage.position_collateral.at(id).write(collateral);
        self.storage.position_debt.at(id).write(debt);
        self.storage.position_tier.at(id).write(tier);
    }

    #[external("private")]
    fn close_position(position_number: Field, collateral: u128, debt: u128) {
        assert(debt > 0, "no such position");
        let me = self.msg_sender();
        let nhk_app = self.context.request_nhk_app(get_public_keys(me).npk_m_hash);
        let id = poseidon2_hash_with_separator([nhk_app, position_number], POSITION_ID_SEPARATOR);
        self.storage.usd_balances.at(me).sub(debt)
            .deliver(MessageDelivery::onchain_unconstrained());
        self.storage.collateral_balances.at(me).add(collateral)
            .deliver(MessageDelivery::onchain_unconstrained());
        self.enqueue_self._close(id, collateral, debt);
    }

    #[external("public")]
    #[only_self]
    fn _close(id: Field, collateral: u128, debt: u128) {
        assert(debt > 0, "no such position");
        assert(self.storage.position_debt.at(id).read() == debt, "debt mismatch");
        assert(self.storage.position_collateral.at(id).read() == collateral, "collateral mismatch");
        self.storage.position_collateral.at(id).write(0);
        self.storage.position_debt.at(id).write(0);
        self.storage.position_tier.at(id).write(0);
        let pool = self.storage.pool_liquidity.read();
        self.storage.pool_liquidity.write(pool + debt);
    }

    #[external("private")]
    fn liquidate(position_id: Field, collateral: u128, debt: u128) {
        assert(debt > 0, "no such position");
        let me = self.msg_sender();
        self.storage.usd_balances.at(me).sub(debt)
            .deliver(MessageDelivery::onchain_unconstrained());
        self.storage.collateral_balances.at(me).add(collateral)
            .deliver(MessageDelivery::onchain_unconstrained());
        self.enqueue_self._liquidate(position_id, collateral, debt);
    }

    #[external("public")]
    #[only_self]
    fn _liquidate(id: Field, collateral: u128, debt: u128) {
        assert(debt > 0, "no such position");
        assert(self.storage.position_debt.at(id).read() == debt, "debt mismatch");
        assert(self.storage.position_collateral.at(id).read() == collateral, "collateral mismatch");
        let tier = self.storage.position_tier.at(id).read();
        let price = self.storage.price_usd_per_collateral.read();
        assert(collateral * price * 100 < debt * liquidation_ratio_percent(tier), "position is healthy");
        self.storage.position_collateral.at(id).write(0);
        self.storage.position_debt.at(id).write(0);
        self.storage.position_tier.at(id).write(0);
        let pool = self.storage.pool_liquidity.read();
        self.storage.pool_liquidity.write(pool + debt);
    }

    #[external("utility")]
    unconstrained fn collateral_balance_of(owner: AztecAddress) -> u128 {
        self.storage.collateral_balances.at(owner).balance_of()
    }

    #[external("utility")]
    unconstrained fn usd_balance_of(owner: AztecAddress) -> u128 {
        self.storage.usd_balances.at(owner).balance_of()
    }

    #[external("utility")]
    unconstrained fn my_position_id(owner: AztecAddress, position_number: Field) -> Field {
        let nhk_app = get_nhk_app(get_public_keys(owner).npk_m_hash);
        poseidon2_hash_with_separator([nhk_app, position_number], POSITION_ID_SEPARATOR)
    }

    #[external("public")]
    #[view]
    fn get_pool_liquidity() -> u128 {
        self.storage.pool_liquidity.read()
    }

    #[external("public")]
    #[view]
    fn get_price() -> u128 {
        self.storage.price_usd_per_collateral.read()
    }

    #[external("public")]
    #[view]
    fn get_position(id: Field) -> [u128; 3] {
        [
            self.storage.position_collateral.at(id).read(),
            self.storage.position_debt.at(id).read(),
            self.storage.position_tier.at(id).read(),
        ]
    }
}
