// SPDX-License-Identifier: MIT
pragma solidity ^0.8.18;

import {Test} from "forge-std/Test.sol";
import {DeployDSCEngine} from "../../script/DeployDSCEngine.s.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {ERC20Mock} from "../../lib/openzeppelin-contracts/contracts/mocks/token/ERC20Mock.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {console} from "forge-std/console.sol";

contract DSCEngineTest is Test {
    DeployDSCEngine deployer;
    DecentralizedStableCoin dsc;
    DSCEngine dscEngine;
    HelperConfig config;
    address ethUSDPriceFeed;
    address weth;
    address wbtc;
    address public USER = makeAddr("USER");
    uint256 constant AMOUNT_COLLATERAL = 10 ether;
    uint256 public constant STARTING_USER_BALANCE = 10 ether;

    function setUp() public {
        deployer = new DeployDSCEngine();
        (dsc, dscEngine, config) = deployer.run();
        (ethUSDPriceFeed,, weth,,) = config.activeNetworkConfig();
        
    }

    ////////////////
    ///constructor Test///
    ////////////////
    address [] public tokenAddresses;
    address [] public priceFeedAddresses;


    function testRevertsIfTokenLengthDoesntMatchPriceFeeds () public {
        tokenAddresses.push(weth);
        priceFeedAddresses.push(weth);
        priceFeedAddresses.push(weth);
        vm.expectRevert(DSCEngine.DSCEngine__TokenAddressIsNotSameAsPriceFeedAddress.selector);    
        new DSCEngine(tokenAddresses,priceFeedAddresses,address (dsc));
    }

    ////////////////
    ///Price Test///
    ////////////////

    function testgetUSDValue() public {
        uint256 ethamount = 15e18;
        uint256 expectedUSD = 30000e18;
        uint256 actualUSD = dscEngine.getUSDValue(weth, ethamount);

        assertEq(expectedUSD, actualUSD);
    }

    function testTokenAmountFromUSD() public 
    {
        uint256 usdAmount=100 ether;
        //since eth is $2000, 100/2000= 0.05
        uint256 expectedWeth= 0.05 ether;
        uint256 actualWeth= dscEngine.getTokenAmountFromUSD(weth,usdAmount);
        assertEq (expectedWeth, actualWeth);
    }

    ///////////////////////////////
    ///Deposite Collateral Test/////
    ///////////////////////////////

    function testRevertIfCollateralZero() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dscEngine), AMOUNT_COLLATERAL);
        vm.expectRevert(DSCEngine.DSCEngine__NeedMoreThanZero.selector);
        dscEngine.depositCollateral(weth, 0);
        vm.stopPrank();
    }
    function testRevertsWithUnapprovedCollateral() public {
        ERC20Mock ranToken= new ERC20Mock();
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__IsNotAllowedToken.selector);
        dscEngine.depositCollateral(address(ranToken),AMOUNT_COLLATERAL);
        vm.stopPrank();
    }
    modifier despositedCollateral ()
    {     vm.startPrank(USER);
          ERC20Mock(weth).mint(USER, STARTING_USER_BALANCE);
        ERC20Mock(wbtc).mint(USER, STARTING_USER_BALANCE);
   
        ERC20Mock(weth).approve(address(dscEngine),10 ether);
        dscEngine.depositCollateral(weth,10 ether);
        vm.stopPrank();
        _;
    }
    function testCanDepositCollateralAndGetAccoutnInfo() public despositedCollateral {
        (uint256 totalDSCMinted, uint256 collateralValueInUSD)= dscEngine.getAccountInformation(USER);
        uint256 expectedTotalDSCMinted = 0; //because the USER didnt mint any DSC yet
        uint256 expectedDepositedAmount= dscEngine.getTokenAmountFromUSD(weth,collateralValueInUSD);
       assertEq(totalDSCMinted,expectedTotalDSCMinted);
       assertEq (AMOUNT_COLLATERAL,expectedDepositedAmount);


    }
}
