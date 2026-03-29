// SPDX-License-Identifier: MIT

// waht are our invariants?
// invariants are conditions that should always hold true. They are used to ensure the integrity and consistency of a system. In the context of a decentralized stablecoin, some possible invariants could be:

// 1. The total supply of DSC should alwaays be less than the total value of collateral in the system.
// 2. getter view functions never revert <- most of the contracts use this.abi

pragma solidity ^0.8.18;

import {Test, console} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Handler} from "./Handler.t.sol";

contract Invariants is StdInvariant, Test {
    // we will write our invariants here.

    DeployDSC deployer;
    DSCEngine dsce;
    DecentralizedStableCoin dsc;
    HelperConfig config;
    address weth;
    address wbtc;
    Handler handler;

    function setUp() external {
        deployer = new DeployDSC();
        (dsc, dsce, config) = deployer.run();
        (,, weth, wbtc,) = config.activeNetworkConfig();
        // targetContract(address(dsce));
        handler = new Handler(dsce, dsc);
        targetContract(address(handler));
    }

    function invariant_protocolMustHaveMoreValueThanTotalSupply() public view {
        uint256 totalSupply = dsc.totalSupply();
        uint256 totalWethDeposited = IERC20(weth).balanceOf(address(dsce));
        uint256 totalbtcDdeposited = IERC20(wbtc).balanceOf(address(dsce));

        uint256 wethValue = dsce.getUsdValue(weth, totalWethDeposited);
        uint256 wbtcValue = dsce.getUsdValue(wbtc, totalbtcDdeposited);

        console.log("wethValue: ", wethValue);
        console.log("wbtcValue: ", wbtcValue);
        console.log("totalSupply: ", totalSupply);
        console.log("times mint is called: ", handler.timesMintisCalled());

        assert(wethValue + wbtcValue >= totalSupply);
    }

    function invariant_getterShouldNotRevert() public view {
        address user = address(this);
        uint256 mockAmount = 1e18;

        address[] memory collateralTokens = dsce.getCollateralTokens();

        dsce.getDsc();
        dsce.getPrecision();
        dsce.getAdditionalFeedPrecision();
        dsce.getLiquidationThreshold();
        dsce.getLiquidationBonus();
        dsce.getLiquidationPrecision();
        dsce.getMinHealthFactor();
        dsce.getHealthFactor();

        dsce.getAccountCollateralValue(user);
        (uint256 totalDscMinted,) = dsce.getAccountInformation(user);

        for (uint256 i = 0; i < collateralTokens.length; i++) {
            address token = collateralTokens[i];
            dsce.getCollateralTokenPriceFeed(token);
            dsce.getCollateralBalanceOfUser(user, token);
            dsce.getUsdValue(token, mockAmount);
            dsce.getTokenAmountFromUsdValue(token, mockAmount);
        }

        if (totalDscMinted > 0) {
            dsce.getHealthFactor(user);
        }
    }
}

