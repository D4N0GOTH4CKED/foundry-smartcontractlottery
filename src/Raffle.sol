// Layout of Contract:
// version
// imports
// errors
// interfaces, libraries, contracts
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

// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {
    VRFCoordinatorV2Interface
} from "lib/chainlink-brownie-contracts/contracts/src/v0.8/vrf/interfaces/VRFCoordinatorV2Interface.sol";
import {VRFConsumerBaseV2} from "lib/chainlink-brownie-contracts/contracts/src/v0.8/vrf/VRFConsumerBaseV2.sol";

/**
 * @title A Sample Raffle Contract
 * @author D4N0
 * @notice This contract is for creating a sample raffle
 * @dev Implements chainlink VFTv2
 */
contract Raffle is VRFConsumerBaseV2 {
    error Raffle__NotEnoughEthSent();
    error Raffle__TransferFailed();
    error Raffle__RaffleNotOpen();
    error Raffle__UpkeepNotNeeded(uint256 currentBalance, uint256 numPlayers, uint256 raffleState);

    /**
     * Type Declearation
     */
    // This is to kepp track of the state of the blockchain
    enum RaffleState {
        OPEN, // 0
        CALCULATING // 1
    }

    /**
     * state variable
     */
    uint16 private constant REQUEST_CONFIRMATIONS = 3;
    uint32 private constant NUM_WORDS = 1;

    uint256 private immutable i_entranceFee; // The fee a user is required to pay to enter this raffle contract
    // Duration of the lottery in seconds
    uint256 private immutable i_interval;
    uint64 private immutable i_subscriptionId;
    bytes32 private immutable i_gasLane;
    VRFCoordinatorV2Interface private immutable i_vrfCoordinator;
    uint32 private immutable i_callbackGasLimit;
    RaffleState private s_raffleState;

    address payable[] private s_players; // This is an array(data structure) that helps keep track of everyone who enters the raffle. Since we need to pay this players, it is  an "address payable"
    uint256 private s_lastTimeStamp;
    address private s_recentWinner;

    /**
     * Events
     */
    event EnteredRaffle(address indexed player);
    event PickedWinner(address indexed winner);
    event RequestedRaffleWinner(uint256 indexed requestId);

    constructor(
        uint256 entranceFee,
        uint256 interval,
        address vrfCoordinator,
        bytes32 gasLane,
        uint64 subscriptionId,
        uint32 callbackGasLimit
    ) VRFConsumerBaseV2(vrfCoordinator) {
        i_entranceFee = entranceFee;
        i_interval = interval;
        i_vrfCoordinator = VRFCoordinatorV2Interface(vrfCoordinator);
        i_gasLane = gasLane;
        i_subscriptionId = subscriptionId;
        i_callbackGasLimit = callbackGasLimit;

        s_raffleState = RaffleState.OPEN;
        s_lastTimeStamp = block.timestamp;
    }

    // We need to pay ticket to enter the raffle and we will set it to usd
    function enterRaffle() public payable {
        // This makes sure  the eth sent is more than the entrance fee - This maintain the minimum fee people need to pay
        if (msg.value < i_entranceFee) {
            revert Raffle__NotEnoughEthSent();
        }

        if (s_raffleState != RaffleState.OPEN) {
            revert Raffle__RaffleNotOpen();
        }
        s_players.push(payable(msg.sender)); // This pushes anyone that pays the raffle into the array
        emit EnteredRaffle(msg.sender);
    }

    /**
     * @dev This is the function that the Chainlink Keeper nodes call
     * they look for `upkeepNeeded` to return True.
     * the following should be true for this to return true:
     * 1. The time interval has passed between raffle runs.
     * 2. The lottery is open.
     * 3. The contract has ETH.
     * 4. Implicity, your subscription is funded with LINK.
     */
    function checkUpKeep(
        bytes memory /* Check Data */
    )
        public
        view
        returns (
            bool upKeepNeeded,
            bytes memory /* performData */
        )
    {
        bool timeHasPassed = (block.timestamp - s_lastTimeStamp) >= i_interval;
        bool isOpen = RaffleState.OPEN == s_raffleState;
        bool hasBalance = address(this).balance > 0;
        bool hasPlayers = s_players.length > 0;
        upKeepNeeded = (timeHasPassed && isOpen && hasBalance && hasPlayers);
        return (upKeepNeeded, "0x0");
    }

    // What do we want this function to do
    // 1. Get a random number
    // 2. Use the random number to pick a winner
    // 3. Be automatically called
    function performUpkeep(
        bytes calldata /* performData */
    )
        external
    {
        (bool upKeepNeeded,) = checkUpKeep("");

        if (!upKeepNeeded) {
            revert Raffle__UpkeepNotNeeded(address(this).balance, s_players.length, uint256(s_raffleState));
        }
        // // check to see if enough time has passed
        // if ((block.timestamp - s_lastTimeStamp) < i_interval) {
        //     revert();
        // }
        // ChainLink vrf works in two tx
        // 1. Request the RNG
        // 2. Get the Random number
        s_raffleState = RaffleState.CALCULATING;

        // This is way to make a request(1)
        uint256 requestId = i_vrfCoordinator.requestRandomWords(
            i_gasLane, // gas lane
            i_subscriptionId,
            REQUEST_CONFIRMATIONS,
            i_callbackGasLimit,
            NUM_WORDS // num of random num
        );
        emit RequestedRaffleWinner(requestId);
    }

    // To receive the random word we will call this function to get our number back - using the VRFConsumerBaseV2( calling to rawFulfillRandomWords)
    // CEI - Checks Effecta Interactions
    function fulfillRandomWords(uint256 /*requestId*/, uint256[] memory randomWords) internal override {
        // using modulo to pick a random winner from our array
        /**
         * if s_players = 10
         * rng = 12
         * 12 % 10 = (2 <-)
         */
        // Effects ( this is where we effects our own contract )
        uint256 indexOfWinner = randomWords[0] % s_players.length;
        address payable winner = s_players[indexOfWinner];
        s_recentWinner = winner;
        s_raffleState = RaffleState.OPEN;

        s_players = new address payable[](0); // resetting the array after random number has been gotten
        s_lastTimeStamp = block.timestamp; // setting new time

        // Interactions (Interact with other contracts)
        (bool success,) = winner.call{value: address(this).balance}("");
        if (!success) {
            revert Raffle__TransferFailed();
        }
        emit PickedWinner(winner); // after the winner has been picked, we are to emit an event
    }

    /**
     * Getter Function
     */
    //- The getter functions helps us get the entrance fee
    /**
     *@dev This function is a getter  function that helps you get the entrance fee
     */
    function getEntranceFee() external view returns (uint256) {
        return i_entranceFee;
    }

    function getRaffleState() external view returns (RaffleState) {
        return s_raffleState;
    }

    function getPlayersArray(uint256 indexOfPlayer) public view returns (address payable) {
        return s_players[indexOfPlayer];
    }

    function getRecentWinner() external view returns (address) {
        return s_recentWinner;
    }

    function getLengthOfPlayers() external view returns (uint256) {
        return s_players.length;
    }

    function getLastTimeStamp() external view returns (uint256) {
        return s_lastTimeStamp;
    }
}

// This are the things learn during this project
// 1. Setting value in the bracket of a constructor - why? and what does tht do
// 2. Errors
// 3. Requires
// 4. Arrays
// 5. Events & Logging
// 6. Blcok.timestamp
// 7. Visibility
// 8. chainlink VRF
// 9. virtual & override
// 10. enum
// 11. CEI
// 12. Chainlink Automations
// 4:44:10
