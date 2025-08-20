// SPDX-License-Identifier: MIT

// This is considered an Exogenous, Decentralized, Anchored (pegged), Crypto Collateralized low volitility coin

// Layout of Contract:
// version
// imports
// interfaces, libraries, contracts
// errors
// Type declarations
// State variables
// Events
// Modifiers
// Functions

// Layout of Functions:
// constructor
// receive function (if exists)
// fallback function (if exists)
// external
// public
// internal
// private
// view & pure functions

pragma solidity ^0.8.19;
import {DecentralizedStableCoin} from "./DecentralizedStableCoin.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {console} from "forge-std/console.sol";
/*
 * @title DSCEngine
 * @author Muhammad Talha Alam
 *
 * The system is designed to be as minimal as possible, and have the tokens maintain a 1 token == $1 peg at all times.
 * This is a stablecoin with the properties:
 * - Exogenously Collateralized
 * - Dollar Pegged
 * - Algorithmically Stable
 *
 * It is similar to DAI if DAI had no governance, no fees, and was backed by only WETH and WBTC.
 *
 * Our DSC system should always be "overcollateralized". At no point, should the value of
 * all collateral < the $ backed value of all the DSC.
 *
 * @notice This contract is the core of the Decentralized Stablecoin system. It handles all the logic
 * for minting and redeeming DSC, as well as depositing and withdrawing collateral.
 * @notice This contract is based on the MakerDAO DSS system
 */

contract DSCEngine is ReentrancyGuard{

    //////////////////
    /// errors ///
    //////////////////
    error DSCEngine__NeedMoreThanZero();
    error DSCEngine__TokenAddressIsNotSameAsPriceFeedAddress ();
    error DSCEngine__IsNotAllowedToken();
    error DSCEngine__TransferFailed();
    error DSCEngine__BreakHealthFactor(uint256 healthFactor);
    error DSCEngine__MintFailed();
    error  DSCEngine__HealthFactorOK();
    error  DSCEngine__HealthFactorNotImproved();


    //////////////////////
    /// state variables ///
    //////////////////////
    uint256 private constant ADDITION_FEED_PRECISION = 1e10;
    uint256 private constant PRECISION = 1e18;
    uint256 private constant LIQUIDATION_THRESHOLD=50; //should have 200% collateral value
    uint256 private constant LIQUIDATION_PRECISION=100;
    uint256 private constant MINIMUM_HEALHT_FACTOR=1;
    uint256 private constant LIQUIDATION_BONUS=10;
 

    mapping (address token => address priceFeeds) private s_PriceFeeds; //it will hold the allowed tokens address with their prices
    mapping (address user => mapping (address token => uint256 amount)) private s_CollateralDeposited; // This mapping tells us which user has how many tokens and the quantity of each token
    mapping (address user => uint amountDSCMinted) private s_DSCMinted; // Total number of DSC minted by the user
    DecentralizedStableCoin private immutable i_DSC;
    address [] private s_CollateralTokens; //list of all tokens deposited for collateral
    


    event CollateralDeposited (address indexed user, address indexed token ,uint256 indexed amount);
    event CollateralRedeemed (address indexed redeemFrom,address indexed redeemTo, address indexed token,uint256 amount);
    //////////////////
    /// Modifier ///
    //////////////////


    modifier moreThanZero (uint256 amount){
        if (amount ==0)
        {
            revert  DSCEngine__NeedMoreThanZero();
        }
        _;     
    }
    // we use this modifier because we allow certain collaterals tokens only 
    modifier isAllowedToken (address token) {
            if (s_PriceFeeds[token]==address(0))
            {
        revert DSCEngine__IsNotAllowedToken();


            }
        _;
        
    }

    //////////////////
    /// functions ///
    //////////////////

/*
 * @prams tokenAddresses hold the address of allowed tokens
 * @prams priceFeedAddresses hold the address of allowed price feed address
 * token addresses [0] maps to priceFeedAddresses [0] because there are multiple allowed tokens and each token is on different chain
 */

    
    constructor (address []  memory tokenAddresses,  address[] memory priceFeedAddresses, address DSCAdress)
    {

        //we only use USD pair e.g Eth/Usd 
        if (tokenAddresses.length != priceFeedAddresses.length) //because each token has pricefeed. if one array is greater than it means either token dont have pricefeed or pricefeed dont have token address
        {
            revert DSCEngine__TokenAddressIsNotSameAsPriceFeedAddress ();
        }
        for  (uint256 i=0; i< tokenAddresses.length;i++)
        {
            s_PriceFeeds[tokenAddresses[i]] = priceFeedAddresses[i]; //for each token in the tokenAddresses array, it maps that token's address to its respective price feed address in the s_PriceFeeds mapping.
            s_CollateralTokens.push(tokenAddresses[i]);
        }
        i_DSC= DecentralizedStableCoin(DSCAdress);
    }

    /////////////////////////  
    /// external functions///
    ////////////////////////
/*
 * @prams tokenCollateralAddress is the address of token deposited as collateral
 * @prams amountCollateral is the amount of collateral desposited
 * @amountToMint how much amount from collateral user wanted to mint
 * @Notice this function will desposit and mint DSC in one transaction
 */

    function depositCollateralAndMintDSC( address tokenCollateralAddress, uint256 amountCollateral, uint256 amountToMint ) external {
            depositCollateral(tokenCollateralAddress,amountCollateral);
            mintDSC(amountToMint);


    }

/*
 * @prams tokenCollateralAddress is the address of token deposited as collateral
 * @prams amountCollateral is the amount of collateral desposited
 */

    function depositCollateral(address tokenCollateralAddress, uint256 amountCollateral) 
    public moreThanZero (amountCollateral) isAllowedToken (tokenCollateralAddress) nonReentrant {

        s_CollateralDeposited[msg.sender][tokenCollateralAddress] += amountCollateral; //we are adding collateral amount on mapping
        emit CollateralDeposited (msg.sender, tokenCollateralAddress,amountCollateral);
        bool success=IERC20(tokenCollateralAddress).transferFrom (msg.sender, tokenCollateralAddress,amountCollateral); //transfer amountCollateral tokens from the msg.sender to the address tokenCollateralAddress
        if (!success)
        {
            revert DSCEngine__TransferFailed();
        }
    }


/*
 * @prams tokenCollateralAddress is the address of collateral to redeem
 * @prams amountCollateral is the amount of collateral to redeem
 * @prams amountDSCToBurn is the amount of DSC to Burn
 * this function burn DSC and redeem underlaying collateral in one transcation 
 */
    
    function redeemCollateralForDSC(address tokenCollateralAddresss, uint256 amountCOllateral, uint256 amountDSCToBurn) public {
        burnDSC(amountDSCToBurn);
        redeemCollateral (tokenCollateralAddresss, amountCOllateral);

    }


    // we check health factor should be over 1 after collateral is redeemed
    // we send token and after that calculate the health factor because its more gas efficient
    // we already know if it revert the token transfer is also reverted.

// to redeem all my collateral (let suppose Eth) i have to convert/burn all minted DSC and get eth. After that i am able to redeem all my collateral
    function redeemCollateral(address tokenCollateralAddress, uint256 amountCollateral) public moreThanZero(amountCollateral) nonReentrant 
    {
        _redeemCollateral (msg.sender, msg.sender,tokenCollateralAddress,amountCollateral);
        _revertIfHealthFactorIsBroken(msg.sender); //revert 
    }


    // Mint or print DSC when collateral is deposited 
    //check if the collateral value is greater and DSC amount, check price feeds
    //amountToMint how much amount from collateral user wanted to mint

    function mintDSC(uint256 amountToMint) public moreThanZero (amountToMint) nonReentrant {

            s_DSCMinted[msg.sender] += amountToMint;
            _revertIfHealthFactorIsBroken (msg.sender);
            bool minted = i_DSC.mint(msg.sender, amountToMint);
            if (!minted)
            {
                revert DSCEngine__MintFailed();

            }

    }
    //Burn DSC when exchange with collateral 
    function burnDSC (uint256 amount) public moreThanZero(amount) {
      
      _burnDSC(amount, msg.sender,msg.sender );
    _revertIfHealthFactorIsBroken(msg.sender); 


    }


    //if the given collateral is less than the mint stable coin. user will liquidate. 
    //Example: Ali despoit $100 worth eth as a collateral and get $50 worth of DSC but now eth value is down and eth become $50. Now the value of DSC is greater then Eth
    // you are now liquidated. Someone else pay $50 worth of DSC and get all of you collateral.
    //$75 backing $50 DSC which is way more than 50%. Liquidator takes $75 backing and burn $50 worth to DSC

    
/*
 * @prams collateral: the erc20 collateral addess to liquidate from the user 
 * @prams user: the user who has broken the health factor. Their _healthfactor should be below MIN_HEALTH_FACTOR
 * @prams debttoCover: the amount of DSC you want to burn to improve the users health factor
 * @notice You can partially liquidate a user .
 *  @notice: You can partially liquidate a user.
 * @notice: You will get a 10% LIQUIDATION_BONUS for taking the users funds.
* @notice: This function working assumes that the protocol will be roughly 150% overcollateralized in order for this
    to work.
* @notice: A known bug would be if the protocol was only 100% collateralized, we wouldn't be able to liquidate
    anyone.
* For example, if the price of the collateral plummeted before anyone could be liquidated.
 */


    function liquidate (address collateral, address user, uint256 debtToCover) external moreThanZero(debtToCover) nonReentrant{


        uint256 startingUserHealthFactor= _healthFactor(user);
        if(startingUserHealthFactor >= MINIMUM_HEALHT_FACTOR)
        {
            revert DSCEngine__HealthFactorOK(); //we revert because this user health factor is good and he is not eligible for liquidation
        }
        //we want to burn their DSC debt and take their collateral
        // let suppose Bad user: $140 ETH , $100 DSC.  The debtToCover is $100. We have to find out how much $100 worth of DSC is.
        uint256 tokenAmountFromDebtCovered=getTokenAmountFromUSD(collateral,debtToCover);
        // And give them a 10% bonus
        // So we are giving the liquidator $110 of WETH for 100 DSC
        // We should implement a feature to liquidate in the event the protocol is insolvent
        // And sweep extra amounts into a treasury
         uint256 bonusCollateral = (tokenAmountFromDebtCovered * LIQUIDATION_BONUS) / LIQUIDATION_PRECISION;
        
        // Figure out how much collateral to recover based on how much burnt
        uint256 totalCollateralToRedeem= tokenAmountFromDebtCovered + bonusCollateral;      
        _redeemCollateral(user,msg.sender,collateral,totalCollateralToRedeem);  
        // Burn DSC equal to debtToCover
        _burnDSC(debtToCover,user,msg.sender);

        uint256 endingUserHealthFactor= _healthFactor(user);
        if(endingUserHealthFactor <=startingUserHealthFactor) //if we didnt improve the health factor we should revert
        {
            revert DSCEngine__HealthFactorNotImproved();
        }
        _revertIfHealthFactorIsBroken(msg.sender); // we check if the health factor of the person who is calling liquidate function is ruined after that we will revert 
    }

    // the function will tell difference between stable coin and collateral 
    function getHealthFactor () external {}

     ///////////////////////////////////
    /// Private & Internal functions///
    ///////////////////////////////////

    /*
    *
    * @dev low-level internal function, do not call unless the function calling it is check for health factors being broken
    * 
     */
        function _burnDSC (uint256 amountDscToBurn,address onBehalfOf, address dscFrom) private {
        s_DSCMinted[onBehalfOf] -=amountDscToBurn; //we subtract the amount of minted DSC
        bool success = i_DSC.transferFrom(dscFrom, address (this),amountDscToBurn); // Transfer from the sender to this contract. msg.sender is anyone who call this function
        if (!success)
        {
            revert DSCEngine__TransferFailed();
        }
    i_DSC.burn(amountDscToBurn); // burn the DSC 
    _revertIfHealthFactorIsBroken(msg.sender); 


    }


function _redeemCollateral (address from, address to, address tokenCollateralAddress, uint256 amountCollateral ) private {

s_CollateralDeposited[from][tokenCollateralAddress] -= amountCollateral; //this mean we are subtracting the desired collateral amount 
        emit CollateralRedeemed (from,to, tokenCollateralAddress, amountCollateral);
    bool success = IERC20(tokenCollateralAddress).transfer (to,amountCollateral);
    if (!success)
    {
        revert DSCEngine__TransferFailed();
    }

}

function _getAccountInformation (address user) private view returns (uint256 totalDSCMinted, uint256 collateralValueInUSD)
{
    totalDSCMinted=s_DSCMinted[user]; //it will tell the total dsc minted by the user.
    collateralValueInUSD= getCollateralValue(user);
}

/*
 * Returns how close user is from liquidation 
  * If user get below 1 they will be liquidated 
*/
  //We need to know the total DSC minted by the user
  //Total colateral desposited by the user
    function _healthFactor (address user) private view returns (uint256) {
      
      (uint256 totalDSCMinted, uint256 collateralValueInUSD) = _getAccountInformation (user);
        
        //With LIQUIDATION_THRESHOLD = 50 and LIQUIDATION_PRECISION = 100, this means that only 50% of the user's total collateral value is considered to be useful.
       //If collateralValueInUSD = 2000 USD:
       //collateralAdjustedForThreshold = (2000 x 50)/ 100 = 1000 USD
       //So, out of $2000 of collateral, $1000 is considered "usable" under this system.
        uint256 collateralAdjustedForThreshold= (collateralValueInUSD * LIQUIDATION_THRESHOLD)/ LIQUIDATION_PRECISION;

        //collateralAdjustedForThreshold = 1000 USD, totalDSCMinted = 500 DSC, PRECISION = 1e8 (100,000,000)
        // value = 1000 x 1e8 / 500 = 2e8. For every unit of DSC minted, the user has $2 of usable collateral

        return (collateralAdjustedForThreshold*PRECISION)/totalDSCMinted;

    }
        //check if they have enough collateral
        //revert if they dont
    function _revertIfHealthFactorIsBroken (address user) internal view {

      uint256 userHealthFactor=  _healthFactor(user);
        if (userHealthFactor < MINIMUM_HEALHT_FACTOR )
        {
            revert DSCEngine__BreakHealthFactor(userHealthFactor);
        }
    }


    ////////////////////////////////////////
    /// Public & External View functions///
    ///////////////////////////////////////
function getTokenAmountFromUSD (address token, uint256 usdAmountInWei) public view returns (uint256)
{

    AggregatorV3Interface priceFeed= AggregatorV3Interface (s_PriceFeeds[token]);
    (,int256 price,,,)=   priceFeed.latestRoundData();
  return  (usdAmountInWei* PRECISION)/(uint256(price) * ADDITION_FEED_PRECISION);


}

function getCollateralValue(address user) public view returns (uint256 tokenCollateralValueInUSD)
{
    //loop through each collateral token,get the amount they have deposited and map it to price and get the total value
        address token;
        uint256 amount;
        for (uint256 i=0; i<s_CollateralTokens.length;i++)
        {
            token=s_CollateralTokens[i]; //get the address of each valid token
            amount=s_CollateralDeposited[user][token]; //get the amount of each token that the user has deposited
            tokenCollateralValueInUSD +=getUSDValue(token,amount);
        }
 
}       

    function getUSDValue (address token, uint256 amount) public view returns (uint256) 
    {
        AggregatorV3Interface priceFeed= AggregatorV3Interface(s_PriceFeeds[token]);

        (,int256 price,,,)=priceFeed.latestRoundData();

        //1 Eth = $1000
        // the return value from chain link will be 1000 * 1e8. you can find the number of decimals from chain link website price feed eth/USD pair
        //the price would be 100,000,000 in Chainlink’s format. when we multiple it with 1e8 the amount and price both will have the same decimal points.abi
        //we divide the total value of price multiple with amount with 1e8 again. This will cancel the 1e8 and the price will be in normal USD form.
        return ((uint256(price) * ADDITION_FEED_PRECISION *amount)/PRECISION );
    }
    
    function getAccountInformation (address user) external view returns (uint256 totalDscMinted, uint256 collateralValueInUsd)
    {
        (totalDscMinted,collateralValueInUsd)= _getAccountInformation(user);

    }
       function getCollateralTokens() public view returns (address[] memory) {
        return s_CollateralTokens;
    }
     function getCollateralBalanceOfUser(address user, address token) external view returns (uint256) {
        return s_CollateralDeposited[user][token];
    }

}
