// SPDX-License-Identifier: MIT

//first we have to find the invariants. Invariants are those conditions which hold there values.
// 1. the total supply of DSC should be less  than the total value of collateral 
// 2. Getter view functions should never revert <-- evergreen invariant 

pragma solidity ^0.8.18;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import { StdInvariant } from "forge-std/StdInvariant.sol";
import { DSCEngine } from "../../../src/DSCEngine.sol";
import { DecentralizedStableCoin } from "../../../src/DecentralizedStableCoin.sol";
import { HelperConfig } from "../../../script/HelperConfig.s.sol";
import { DeployDSCEngine} from "../../script/DeployDSCEngine.s.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Handler} from "../Fuzz/Handler.t.sol";


contract OpenInvariantsTest is StdInvariant, Test {

    DeployDSCEngine deployer;
    DSCEngine dscEngine;
    DecentralizedStableCoin dsc;
    HelperConfig config;
    address weth;
    address wbtc;
     Handler handler1;


     function setUp() external {
        deployer = new DeployDSCEngine();
       (dsc,dscEngine,config) =deployer.run();
        (,,weth,wbtc,)=config.activeNetworkConfig();
            
//        targetContract(address(dscEngine)); used for open test. we are telling foundry to go wild and test everything
        handler1= new Handler (dscEngine,dsc);
        targetContract (address(handler1)); //used when we want handler
    }
        function invariant_protocolMustHaveMoreValueThatTotalSupplyDollars () public view {
            //get the value of all the collateral in protocol   
            //compare it with all the debt (dsc)
            //calls and reverts are important if both are same. It means your all calls are reverted and nothing is checked.
      
        uint256 totalSupply= dsc.totalSupply(); //it give us the total dsc minted
        uint256 totalWethDeposited = IERC20 (weth).balanceOf(address(dscEngine));
        uint256 totalWbtcDeposited = IERC20 (wbtc).balanceOf(address(dscEngine));
        
      uint256 wethValue= dscEngine.getUSDValue(weth,totalWethDeposited);
     uint256 wbtcValue= dscEngine.getUSDValue(wbtc,totalWbtcDeposited);



               assert (wethValue+wbtcValue >= totalSupply); //this mean the total collateral value should be greater than total supply
        
        }

}
