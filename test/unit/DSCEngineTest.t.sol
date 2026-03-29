// SPDX-License-Identifier: MIT

pragma solidity ^0.8.18;

import {Test} from "forge-std/Test.sol";
import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {ERC20Mock} from "../mocks/ERC20Mock.sol";
import {MockV3Aggregator} from "../mocks/MockV3Aggregator.sol";

contract FailingTransferFromToken is ERC20Mock {
    constructor(address initialAccount, uint256 initialBalance)
        ERC20Mock("BAD_TF", "BAD_TF", initialAccount, initialBalance)
    {}

    function transferFrom(address, address, uint256) public pure override returns (bool) {
        return false;
    }
}

contract FailingTransferToken is ERC20Mock {
    constructor(address initialAccount, uint256 initialBalance)
        ERC20Mock("BAD_T", "BAD_T", initialAccount, initialBalance)
    {}

    function transfer(address, uint256) public pure override returns (bool) {
        return false;
    }
}

contract DSCEngineTest is Test {
    DeployDSC deployer;
    DecentralizedStableCoin dsc;
    DSCEngine engine;
    HelperConfig config;
    address ethUsdPriceFeed;
    address btcUsdPriceFeed;
    address weth;

    address public USER = makeAddr("user");
    address public LIQUIDATOR = makeAddr("liquidator");
    uint256 public constant AMOUNT_COLLATERAL = 10 ether;
    uint256 public constant STARTING_ERC20_BALANCE = 10 ether;
    uint256 public constant AMOUNT_TO_MINT = 1000 ether;
    uint256 public constant MAX_MINT = 10_000 ether;

    function setUp() public {
        deployer = new DeployDSC();
        (dsc, engine, config) = deployer.run();
        (ethUsdPriceFeed, btcUsdPriceFeed, weth,,) = config.activeNetworkConfig();
        ERC20Mock(weth).mint(USER, STARTING_ERC20_BALANCE);
    }

    /////////////////
    ///constructor test ///
    /////////////////

    address[] public tokenAddresses;
    address[] public priceFeedAddresses;

    function testRevertIfTokenLengthDoesntMatchPriceFeedLength() public {
        tokenAddresses.push(weth);
        priceFeedAddresses.push(ethUsdPriceFeed);
        priceFeedAddresses.push(btcUsdPriceFeed);

        vm.expectRevert(DSCEngine.DSCEngine__TokenAddressesAndPriceFeedAddressesAmountsDontMatch.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
    }

    /////////////////
    /// Price test ///
    /////////////////

    function testgetUsdValue() public view {
        uint256 ethAmount = 15e18;
        uint256 expectedUsdValue = 30000e18; // 15 ETH * $2000/ETH = $30000
        uint256 actualUsdValue = engine.getUsdValue(weth, ethAmount);
        assertEq(expectedUsdValue, actualUsdValue);
    }

    function testgetTokenAmountFromUsd() public {
        uint256 usdAmount = 100 ether;
        uint256 expectedWeth = 0.05 ether; // $100 / $2000/ETH = 0.05 ETH
        uint256 actualWeth = engine.getTokenAmountFromUsdValue(weth, usdAmount);
        assertEq(expectedWeth, actualWeth);
    }

    /////////////////
    /// deposit collateral test ///
    /////////////////

    function testRevertsIfCollateralZero() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.DepositCollateral(weth, 0);
        vm.stopPrank();
    }

    function testRevertsWithUnapprovedCollateral() public {
        ERC20Mock ranToken = new ERC20Mock("RAN", "RAN", USER, AMOUNT_COLLATERAL);
        vm.startPrank(USER);
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__TokenNotAllowed.selector, address(ranToken)));
        engine.DepositCollateral(address(ranToken), AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    modifier depositedCollateral() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.DepositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        _;
    }

    modifier depositedAndMinted() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.DepositCollateral(weth, AMOUNT_COLLATERAL);
        engine.mintDsc(AMOUNT_TO_MINT);
        vm.stopPrank();
        _;
    }

    function testCanDepositedCollateralAndGetAccountInfo() public depositedCollateral {
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = engine.getAccountInformation(USER);

        uint256 expectedTotalDscMinted = 0;
        uint256 expectedDepositAmount = engine.getTokenAmountFromUsdValue(weth, collateralValueInUsd);
        assertEq(totalDscMinted, expectedTotalDscMinted);
        assertEq(AMOUNT_COLLATERAL, expectedDepositAmount);
    }

    function testDepositCollateralAndMintDsc() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.DepositCollateralAndMintDsc(weth, AMOUNT_COLLATERAL, AMOUNT_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = engine.getAccountInformation(USER);
        assertEq(totalDscMinted, AMOUNT_TO_MINT);
    }

    function testMintDscRevertsIfAmountIsZero() public depositedCollateral {
        vm.prank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.mintDsc(0);
    }

    function testMintDscRevertsIfHealthFactorIsBroken() public {
        vm.prank(USER);
        vm.expectRevert();
        engine.mintDsc(1 ether);
    }

    function testCanMintDsc() public depositedCollateral {
        vm.prank(USER);
        engine.mintDsc(AMOUNT_TO_MINT);

        (uint256 totalDscMinted,) = engine.getAccountInformation(USER);
        assertEq(totalDscMinted, AMOUNT_TO_MINT);
    }

    function testBurnDscRevertsIfAmountZero() public depositedAndMinted {
        vm.startPrank(USER);
        dsc.approve(address(engine), AMOUNT_TO_MINT);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.burnDsc(0);
        vm.stopPrank();
    }

    function testCanBurnDsc() public depositedAndMinted {
        vm.startPrank(USER);
        dsc.approve(address(engine), AMOUNT_TO_MINT);
        engine.burnDsc(100 ether);
        vm.stopPrank();

        (uint256 totalDscMinted,) = engine.getAccountInformation(USER);
        assertEq(totalDscMinted, 900 ether);
    }

    function testRedeemCollateralRevertsIfAmountZero() public depositedCollateral {
        vm.prank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.redeemCollateral(weth, 0);
    }

    function testCanRedeemCollateral() public depositedAndMinted {
        vm.prank(USER);
        engine.redeemCollateral(weth, 1 ether);

        uint256 userBalance = ERC20Mock(weth).balanceOf(USER);
        assertEq(userBalance, 1 ether);
    }

    function testRedeemCollateralRevertsIfHealthFactorBreaks() public depositedCollateral {
        vm.startPrank(USER);
        engine.mintDsc(MAX_MINT);
        vm.expectRevert();
        engine.redeemCollateral(weth, 1 ether);
        vm.stopPrank();
    }

    function testCanRedeemCollateralForDsc() public depositedAndMinted {
        vm.startPrank(USER);
        dsc.approve(address(engine), AMOUNT_TO_MINT);
        engine.redeemCollateralForDsc(weth, 1 ether, 100 ether);
        vm.stopPrank();

        (uint256 totalDscMinted,) = engine.getAccountInformation(USER);
        assertEq(totalDscMinted, 900 ether);
    }

    function testLiquidateRevertsIfDebtToCoverIsZero() public {
        vm.expectRevert(DSCEngine.DSCEngine__NeedsMoreThanZero.selector);
        engine.liquidate(weth, USER, 0);
    }

    function testLiquidateRevertsIfUserHealthFactorIsOk() public depositedAndMinted {
        vm.prank(LIQUIDATOR);
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorOk.selector);
        engine.liquidate(weth, USER, 100 ether);
    }

    function testCanLiquidate() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.DepositCollateral(weth, AMOUNT_COLLATERAL);
        engine.mintDsc(MAX_MINT);
        vm.stopPrank();

        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(1500e8);

        ERC20Mock(weth).mint(LIQUIDATOR, STARTING_ERC20_BALANCE);
        vm.startPrank(LIQUIDATOR);
        ERC20Mock(weth).approve(address(engine), STARTING_ERC20_BALANCE);
        engine.DepositCollateral(weth, STARTING_ERC20_BALANCE);
        engine.mintDsc(AMOUNT_TO_MINT);
        dsc.approve(address(engine), AMOUNT_TO_MINT);
        engine.liquidate(weth, USER, 1000 ether);
        vm.stopPrank();

        (uint256 userMinted,) = engine.getAccountInformation(USER);
        uint256 liquidatorWethBalance = ERC20Mock(weth).balanceOf(LIQUIDATOR);
        assertEq(userMinted, 9000 ether);
        assertEq(liquidatorWethBalance, 733333333333333332);
    }

    function testDepositCollateralRevertsOnFailedTransferFrom() public {
        DecentralizedStableCoin localDsc = new DecentralizedStableCoin();
        address[] memory localTokens = new address[](1);
        address[] memory localFeeds = new address[](1);
        FailingTransferFromToken badToken = new FailingTransferFromToken(address(this), AMOUNT_COLLATERAL);
        MockV3Aggregator feed = new MockV3Aggregator(8, 2000e8);
        localTokens[0] = address(badToken);
        localFeeds[0] = address(feed);

        DSCEngine localEngine = new DSCEngine(localTokens, localFeeds, address(localDsc));
        localDsc.transferOwnership(address(localEngine));

        badToken.approve(address(localEngine), AMOUNT_COLLATERAL);
        vm.expectRevert(DSCEngine.DSCEngine__TransferFailed.selector);
        localEngine.DepositCollateral(address(badToken), AMOUNT_COLLATERAL);
    }

    function testRedeemCollateralRevertsOnFailedTransfer() public {
        DecentralizedStableCoin localDsc = new DecentralizedStableCoin();
        address[] memory localTokens = new address[](1);
        address[] memory localFeeds = new address[](1);
        FailingTransferToken badToken = new FailingTransferToken(address(this), AMOUNT_COLLATERAL);
        MockV3Aggregator feed = new MockV3Aggregator(8, 2000e8);
        localTokens[0] = address(badToken);
        localFeeds[0] = address(feed);

        DSCEngine localEngine = new DSCEngine(localTokens, localFeeds, address(localDsc));
        localDsc.transferOwnership(address(localEngine));

        badToken.approve(address(localEngine), AMOUNT_COLLATERAL);
        localEngine.DepositCollateral(address(badToken), AMOUNT_COLLATERAL);

        vm.expectRevert(DSCEngine.DSCEngine__TransferFailed.selector);
        localEngine.redeemCollateral(address(badToken), 1 ether);
    }

    function testGetHealthFactorDefaultValue() public view {
        uint256 hf = engine.getHealthFactor();
        assertEq(hf, 0);
    }
}
