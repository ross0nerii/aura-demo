use aztec::{protocol::address::AztecAddress, test::helpers::test_environment::TestEnvironment};
use aura_lending::AuraLending;

unconstrained fn setup() -> (TestEnvironment, AztecAddress, AztecAddress, AztecAddress) {
    let mut env = TestEnvironment::new();
    let alice = env.create_light_account();
    let bob = env.create_light_account();
    let aura = env.deploy("@aura_lending/AuraLending").with_public_initializer(
        alice,
        AuraLending::interface().constructor(alice, 2)
    );
    env.call_private(alice, AuraLending::at(aura).faucet());
    env.call_private(bob, AuraLending::at(aura).faucet());
    env.call_private(alice, AuraLending::at(aura).supply_liquidity(500));
    (env, aura, alice, bob)
}

#[test]
unconstrained fn borrow_and_repay() {
    let (env, aura, _alice, bob) = setup();
    env.call_private(bob, AuraLending::at(aura).open_position(100, 100, 0, 1));
    let id = env.execute_utility(AuraLending::at(aura).my_position_id(bob, 1));
    let position = env.view_public(AuraLending::at(aura).get_position(id));
    assert(position == [100, 115, 0]);
    assert(env.view_public(AuraLending::at(aura).get_pool_liquidity()) == 400);
    env.call_private(bob, AuraLending::at(aura).close_position(1, 100, 115));
    assert(env.view_public(AuraLending::at(aura).get_position(id)) == [0, 0, 0]);
    assert(env.view_public(AuraLending::at(aura).get_pool_liquidity()) == 515);
    assert(env.execute_utility(AuraLending::at(aura).collateral_balance_of(bob)) == 1000);
    assert(env.execute_utility(AuraLending::at(aura).usd_balance_of(bob)) == 985);
}

#[test(should_fail_with = "not enough collateral")]
unconstrained fn reject_unsafe_loan() {
    let (env, aura, _alice, bob) = setup();
    env.call_private(bob, AuraLending::at(aura).open_position(1, 100, 0, 1));
}

#[test(should_fail_with = "pool too small")]
unconstrained fn reject_insufficient_pool() {
    let (env, aura, _alice, bob) = setup();
    env.call_private(bob, AuraLending::at(aura).open_position(1000, 600, 0, 1));
}

#[test(should_fail_with = "position id already used")]
unconstrained fn reject_reused_position_id() {
    let (env, aura, _alice, bob) = setup();
    env.call_private(bob, AuraLending::at(aura).open_position(100, 100, 0, 1));
    env.call_private(bob, AuraLending::at(aura).open_position(100, 100, 0, 1));
}

#[test(should_fail_with = "debt mismatch")]
unconstrained fn reject_cross_owner_repayment() {
    let (env, aura, alice, bob) = setup();
    env.call_private(bob, AuraLending::at(aura).open_position(100, 100, 0, 1));
    env.call_private(alice, AuraLending::at(aura).close_position(1, 100, 115));
}

#[test(should_fail_with = "position is healthy")]
unconstrained fn reject_healthy_liquidation() {
    let (env, aura, alice, bob) = setup();
    env.call_private(bob, AuraLending::at(aura).open_position(100, 100, 0, 1));
    let id = env.execute_utility(AuraLending::at(aura).my_position_id(bob, 1));
    env.call_private(alice, AuraLending::at(aura).liquidate(id, 100, 115));
}

#[test]
unconstrained fn liquidate_unhealthy_position() {
    let (env, aura, alice, bob) = setup();
    env.call_private(bob, AuraLending::at(aura).open_position(100, 100, 0, 1));
    let id = env.execute_utility(AuraLending::at(aura).my_position_id(bob, 1));
    env.call_public(alice, AuraLending::at(aura).set_price(1));
    env.call_private(alice, AuraLending::at(aura).liquidate(id, 100, 115));
    assert(env.view_public(AuraLending::at(aura).get_position(id)) == [0, 0, 0]);
    assert(env.execute_utility(AuraLending::at(aura).collateral_balance_of(alice)) == 1100);
}

#[test(should_fail_with = "only admin")]
unconstrained fn reject_unauthorised_price_change() {
    let (env, aura, _alice, bob) = setup();
    env.call_public(bob, AuraLending::at(aura).set_price(1));
}
