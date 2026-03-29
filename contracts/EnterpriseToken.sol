// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/security/Pausable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

/**
 * @title EnterpriseToken
 * @dev Enterprise-grade governance token with vesting and delegation
 * @notice Implements comprehensive token features for enterprise governance
 */
contract EnterpriseToken is 
    ERC20,
    ERC20Votes,
    ERC20Permit,
    AccessControl,
    Pausable,
    ReentrancyGuard
{
    // Roles
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant BURNER_ROLE = keccak256("BURNER_ROLE");
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    // Vesting parameters
    struct VestingSchedule {
        address beneficiary;
        uint256 totalAmount;
        uint256 startTimestamp;
        uint256 duration;
        uint256 cliffDuration;
        uint256 amountReleased;
        bool isActive;
    }

    // State variables
    uint256 public constant MAX_SUPPLY = 1000000000e18; // 1B tokens
    uint256 public constant INITIAL_SUPPLY = 100000000e18; // 100M tokens
    
    mapping(address => VestingSchedule) public vestingSchedules;
    mapping(address => bool) public isVestingActive;
    
    uint256 public totalVestingAmount;
    uint256 public totalVestingReleased;
    address public governanceContract;
    
    // Events
    event TokensMinted(address indexed to, uint256 amount);
    event TokensBurned(address indexed from, uint256 amount);
    event VestingScheduleCreated(
        address indexed beneficiary,
        uint256 amount,
        uint256 startTimestamp,
        uint256 duration,
        uint256 cliffDuration
    );
    event VestingScheduleRevoked(address indexed beneficiary);
    event TokensReleased(address indexed beneficiary, uint256 amount);
    event GovernanceContractUpdated(address indexed newGovernanceContract);

    // Errors
    error MaxSupplyReached(uint256 currentSupply, uint256 maxSupply);
    error InsufficientVestingBalance(uint256 requested, uint256 available);
    error VestingNotActive(address beneficiary);
    error CliffNotReached(uint256 currentTime, uint256 cliffEnd);
    error InvalidVestingParameters();
    error OnlyGovernanceContract();
    error ZeroAddress();

    constructor() 
        ERC20("Enterprise Governance Token", "EGT")
        ERC20Permit("Enterprise Governance Token")
    {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(BURNER_ROLE, msg.sender);
        _grantRole(ADMIN_ROLE, msg.sender);
        
        // Mint initial supply to deployer
        _mint(msg.sender, INITIAL_SUPPLY);
        emit TokensMinted(msg.sender, INITIAL_SUPPLY);
    }

    /**
     * @dev Mints new tokens with supply limit
     */
    function mint(address to, uint256 amount) 
        external 
        onlyRole(MINTER_ROLE)
        whenNotPaused
        nonReentrant
    {
        if (to == address(0)) revert ZeroAddress();
        
        uint256 currentSupply = totalSupply();
        if (currentSupply + amount > MAX_SUPPLY) {
            revert MaxSupplyReached(currentSupply, MAX_SUPPLY);
        }
        
        _mint(to, amount);
        emit TokensMinted(to, amount);
    }

    /**
     * @dev Burns tokens from caller
     */
    function burn(uint256 amount) 
        external 
        whenNotPaused
        nonReentrant
    {
        if (amount == 0) revert InvalidVestingParameters();
        
        _burn(msg.sender, amount);
        emit TokensBurned(msg.sender, amount);
    }

    /**
     * @dev Creates a new vesting schedule
     */
    function createVestingSchedule(
        address beneficiary,
        uint256 amount,
        uint256 startTimestamp,
        uint256 duration,
        uint256 cliffDuration
    ) 
        external 
        onlyRole(MINTER_ROLE)
        whenNotPaused
        nonReentrant
    {
        if (beneficiary == address(0)) revert ZeroAddress();
        if (amount == 0 || duration == 0) revert InvalidVestingParameters();
        if (isVestingActive[beneficiary]) revert VestingNotActive(beneficiary);
        
        // Check supply limit
        uint256 currentSupply = totalSupply();
        uint256 newTotalVesting = totalVestingAmount + amount;
        if (currentSupply + newTotalVesting > MAX_SUPPLY) {
            revert MaxSupplyReached(currentSupply, MAX_SUPPLY);
        }
        
        vestingSchedules[beneficiary] = VestingSchedule({
            beneficiary: beneficiary,
            totalAmount: amount,
            startTimestamp: startTimestamp,
            duration: duration,
            cliffDuration: cliffDuration,
            amountReleased: 0,
            isActive: true
        });
        
        isVestingActive[beneficiary] = true;
        totalVestingAmount += amount;
        
        emit VestingScheduleCreated(beneficiary, amount, startTimestamp, duration, cliffDuration);
    }

    /**
     * @dev Releases vested tokens
     */
    function releaseVestedTokens() 
        external 
        whenNotPaused
        nonReentrant
    {
        VestingSchedule storage schedule = vestingSchedules[msg.sender];
        if (!schedule.isActive) revert VestingNotActive(msg.sender);
        
        uint256 releasableAmount = _calculateReleasableAmount(schedule);
        if (releasableAmount == 0) return;
        
        schedule.amountReleased += releasableAmount;
        totalVestingReleased += releasableAmount;
        
        _mint(msg.sender, releasableAmount);
        emit TokensReleased(msg.sender, releasableAmount);
    }

    /**
     * @dev Revokes a vesting schedule
     */
    function revokeVestingSchedule(address beneficiary) 
        external 
        onlyRole(ADMIN_ROLE)
        whenNotPaused
        nonReentrant
    {
        VestingSchedule storage schedule = vestingSchedules[beneficiary];
        if (!schedule.isActive) revert VestingNotActive(beneficiary);
        
        // Release any vested tokens before revoking
        uint256 releasableAmount = _calculateReleasableAmount(schedule);
        if (releasableAmount > 0) {
            schedule.amountReleased += releasableAmount;
            totalVestingReleased += releasableAmount;
            _mint(beneficiary, releasableAmount);
            emit TokensReleased(beneficiary, releasableAmount);
        }
        
        // Refund remaining tokens to the contract
        uint256 remainingAmount = schedule.totalAmount - schedule.amountReleased;
        totalVestingAmount -= remainingAmount;
        
        schedule.isActive = false;
        isVestingActive[beneficiary] = false;
        
        emit VestingScheduleRevoked(beneficiary);
    }

    /**
     * @dev Sets the governance contract address
     */
    function setGovernanceContract(address _governanceContract) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        if (_governanceContract == address(0)) revert ZeroAddress();
        governanceContract = _governanceContract;
        emit GovernanceContractUpdated(_governanceContract);
    }

    /**
     * @dev Pauses all token operations
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @dev Unpauses all token operations
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    /**
     * @dev Returns the releasable amount for a vesting schedule
     */
    function getReleasableAmount(address beneficiary) 
        external 
        view 
        returns (uint256) 
    {
        VestingSchedule storage schedule = vestingSchedules[beneficiary];
        if (!schedule.isActive) return 0;
        
        return _calculateReleasableAmount(schedule);
    }

    /**
     * @dev Returns vesting schedule details
     */
    function getVestingSchedule(address beneficiary) 
        external 
        view 
        returns (
            address _beneficiary,
            uint256 totalAmount,
            uint256 startTimestamp,
            uint256 duration,
            uint256 cliffDuration,
            uint256 amountReleased,
            bool isActive,
            uint256 releasableAmount
        ) 
    {
        VestingSchedule storage schedule = vestingSchedules[beneficiary];
        return (
            schedule.beneficiary,
            schedule.totalAmount,
            schedule.startTimestamp,
            schedule.duration,
            schedule.cliffDuration,
            schedule.amountReleased,
            schedule.isActive,
            _calculateReleasableAmount(schedule)
        );
    }

    /**
     * @dev Returns token statistics
     */
    function getTokenStats() 
        external 
        view 
        returns (
            uint256 totalSupply,
            uint256 maxSupply,
            uint256 totalVesting,
            uint256 totalVestingReleased,
            uint256 circulatingSupply
        ) 
    {
        uint256 _totalSupply = totalSupply();
        return (
            _totalSupply,
            MAX_SUPPLY,
            totalVestingAmount,
            totalVestingReleased,
            _totalSupply - totalVestingAmount + totalVestingReleased
        );
    }

    /**
     * @dev Calculates the releasable amount for a vesting schedule
     */
    function _calculateReleasableAmount(VestingSchedule storage schedule) 
        private 
        view 
        returns (uint256) 
    {
        uint256 currentTime = block.timestamp;
        
        // Check if cliff has passed
        uint256 cliffEnd = schedule.startTimestamp + schedule.cliffDuration;
        if (currentTime < cliffEnd) {
            revert CliffNotReached(currentTime, cliffEnd);
        }
        
        // Calculate elapsed time
        uint256 elapsedTime = currentTime - schedule.startTimestamp;
        
        // Calculate vested amount
        uint256 vestedAmount;
        if (elapsedTime >= schedule.duration) {
            vestedAmount = schedule.totalAmount;
        } else {
            vestedAmount = (schedule.totalAmount * elapsedTime) / schedule.duration;
        }
        
        // Return releasable amount (vested - already released)
        return vestedAmount - schedule.amountReleased;
    }

    // Required overrides for ERC20Votes
    function _afterTokenTransfer(
        address from,
        address to,
        uint256 amount
    ) 
        internal 
        override(ERC20, ERC20Votes) 
    {
        super._afterTokenTransfer(from, to, amount);
    }

    function _mint(address to, uint256 amount) 
        internal 
        override(ERC20) 
    {
        super._mint(to, amount);
    }

    function _burn(address from, uint256 amount) 
        internal 
        override(ERC20) 
    {
        super._burn(from, amount);
    }
}
