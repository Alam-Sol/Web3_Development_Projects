// SPDX-License-Identifier:MIT
//Purpose of handler is to create a fuzz test with some sense. E.g we can not withdraw collateral before despositing it
//In fuzz test random functions with random values called. There is no sequence so sometime withdraw call before deposit
//Withdraw before deposite fail the transcation and it has no use. 
//handler create a sense in fuzz test to minimize the fail and useless test attempts.
pragma solidity ^0.8.18;
import { StdUtils } from "forge-std/StdUtils.sol";
import { Test } from "forge-std/Test.sol";
import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";
import { DSCEngine, AggregatorV3Interface } from "../../../src/DSCEngine.sol";
import { DecentralizedStableCoin } from "../../../src/DecentralizedStableCoin.sol";

contract Handler is StdUtils, Test {
    DSCEngine dscEngine;
    DecentralizedStableCoin dsc;
     ERC20Mock public weth;
    ERC20Mock public wbtc;
    // we use uint96 maximum value so if the collateral is added again it will not overflow. 
    //After Max value of uint256 if we add 1 it will overflow. that why we use uint96 
    uint256 public constant MAX_DEPOSIT_SIZE = type(uint96).max; 

    constructor(DSCEngine _dscEngine,DecentralizedStableCoin _dsc) {
        dscEngine=_dscEngine;
        dsc=_dsc;
          address[] memory collateralTokens = dscEngine.getCollateralTokens();
         weth = ERC20Mock(collateralTokens[0]);
         wbtc = ERC20Mock(collateralTokens[1]);
        
    }

    function depositCollateral (uint256 collateralSeed,uint256 amountCollateral) public {
       
        ERC20Mock collateral= _getCollateralFromSeed(collateralSeed);
        // We add this line because our fuzz test keep reverting due to the value of collateral is 0 and it throw more than zero error
        amountCollateral= bound(amountCollateral,1,MAX_DEPOSIT_SIZE); 
         vm.startPrank(msg.sender);
         collateral.mint(msg.sender, amountCollateral);
         collateral.approve(address(dscEngine),amountCollateral);
         dscEngine.depositCollateral(address(collateral),amountCollateral);
         vm.stopPrank();

    }
      function redeemCollateral(uint256 collateralSeed, uint256 amountCollateral) public {
      ERC20Mock collateral= _getCollateralFromSeed(collateralSeed);
        uint256 maxCollateralToRedeem= dscEngine.getCollateralBalanceOfUser(address(collateral),msg.sender);

        amountCollateral = bound(amountCollateral, 0, maxCollateralToRedeem);
        // we added if condition because sometime maxcollateralToRedeem can be 0 so the result will be zero
        if(amountCollateral ==0)
        {
            return;
        }

        dscEngine.redeemCollateral(address(collateral), amountCollateral);
    }
//  we have to find what are the requirements to run this functinonally successfully
// More than zero and the total mintDSC should always be less than total supply
     function mintDsc(uint256 amount) public {
        (uint256 totalDSCMinted, uint256 collateralValueInUsd)= dscEngine.getAccountInformation(msg.sender);
        int256 maxDSCToMint= (int256(collateralValueInUsd)/2) - int256(totalDSCMinted);
        if(maxDSCToMint < 0)
        {
            return;
        }
         amount= bound(amount, 0, uint256( maxDSCToMint));
        if(amount<0)
        {
            return;
        }
        vm.startPrank(msg.sender);
        dscEngine.mintDSC(amount);
        vm.stopPrank();
    }
    //We write this function because all of our test failed. The reason is we have to give a valid collateral address to deposit collateral
    //In this case only weth and wbtc are valid collateral address so we write this function so the system randomly 
    //choose between them and move forward with the testing
    function _getCollateralFromSeed (uint256 collateralSeed) private view returns (ERC20Mock)
    {
        if (collateralSeed %2==0)
        {
            return weth;
        }
            return wbtc;
        
    }
}