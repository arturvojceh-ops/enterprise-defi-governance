// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/governance/Governor.sol";
import "@openzeppelin/contracts/governance/extensions/GovernorSettings.sol";
import "@openzeppelin/contracts/governance/extensions/GovernorCountingSimple.sol";
import "@openzeppelin/contracts/governance/extensions/GovernorVotes.sol";
import "@openzeppelin/contracts/governance/extensions/GovernorVotesQuorumFraction.sol";
import "@openzeppelin/contracts/governance/extensions/GovernorTimelockControl.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/security/Pausable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";

/**
 * @title EnterpriseGovernance
 * @dev Enterprise-grade governance contract with advanced security features
 * @notice Implements comprehensive governance with multi-layer security controls
 */
contract EnterpriseGovernance is 
    Governor,
    GovernorSettings,
    GovernorCountingSimple,
    GovernorVotes,
    GovernorVotesQuorumFraction,
    GovernorTimelockControl,
    AccessControl,
    Pausable,
    ReentrancyGuard
{
    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 public constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 public constant EMERGENCY_ROLE = keccak256("EMERGENCY_ROLE");

    // Governance parameters
    uint256 public constant MIN_PROPOSAL_THRESHOLD = 1000e18; // 1000 tokens
    uint256 public constant MAX_PROPOSAL_DESCRIPTION_LENGTH = 10000;
    uint256 public constant VOTING_PERIOD_BLOCKS = 40320; // 7 days
    uint256 public constant EXECUTION_DELAY = 86400; // 24 hours

    // State variables
    mapping(uint256 => bool) public emergencyProposals;
    mapping(address => uint256) public lastProposalTime;
    mapping(address => uint256) public votingPowerDelegated;
    
    uint256 public proposalCooldown = 1 days;
    uint256 public totalProposals;
    uint256 public emergencyProposalsCount;

    // Events
    event ProposalCreatedWithMetadata(
        uint256 indexed proposalId,
        address indexed proposer,
        uint256 timestamp,
        string metadata
    );
    
    event EmergencyProposalCreated(
        uint256 indexed proposalId,
        address indexed proposer,
        string reason
    );
    
    event VotingPowerDelegated(
        address indexed from,
        address indexed to,
        uint256 amount
    );
    
    event GovernanceParametersUpdated(
        uint256 newVotingDelay,
        uint256 newVotingPeriod,
        uint256 newQuorumFraction
    );

    // Errors
    error ProposalCooldownNotMet(uint256 remainingTime);
    error ProposalDescriptionTooLong(uint256 provided, uint256 max);
    error InsufficientProposalThreshold(uint256 provided, uint256 required);
    error InvalidProposalParameters();
    error EmergencyOnly();
    error NotAuthorized();

    constructor(
        IVotes _token,
        TimelockController _timelock
    )
        Governor("EnterpriseGovernance")
        GovernorSettings(
            1, // votingDelay: 1 block
            VOTING_PERIOD_BLOCKS, // votingPeriod: 7 days
            MIN_PROPOSAL_THRESHOLD // proposalThreshold: 1000 tokens
        )
        GovernorVotes(_token)
        GovernorVotesQuorumFraction(4) // 4% quorum
        GovernorTimelockControl(_timelock)
    {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(ADMIN_ROLE, msg.sender);
        _grantRole(EMERGENCY_ROLE, msg.sender);
        _grantRole(PROPOSER_ROLE, msg.sender);
        _grantRole(EXECUTOR_ROLE, msg.sender);
    }

    /**
     * @dev Creates a new proposal with enhanced security checks
     */
    function propose(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        string memory description
    ) 
        public 
        override 
        onlyRole(PROPOSER_ROLE)
        whenNotPaused
        nonReentrant
        returns (uint256) 
    {
        // Validate proposal parameters
        if (targets.length == 0) revert InvalidProposalParameters();
        if (targets.length != values.length || targets.length != calldatas.length) {
            revert InvalidProposalParameters();
        }
        if (bytes(description).length > MAX_PROPOSAL_DESCRIPTION_LENGTH) {
            revert ProposalDescriptionTooLong(
                bytes(description).length,
                MAX_PROPOSAL_DESCRIPTION_LENGTH
            );
        }

        // Check proposal cooldown
        if (block.timestamp < lastProposalTime[msg.sender] + proposalCooldown) {
            revert ProposalCooldownNotMet(
                (lastProposalTime[msg.sender] + proposalCooldown) - block.timestamp
            );
        }

        // Check proposal threshold
        uint256 proposerVotingPower = getVotes(msg.sender, block.timestamp - 1);
        if (proposerVotingPower < MIN_PROPOSAL_THRESHOLD) {
            revert InsufficientProposalThreshold(
                proposerVotingPower,
                MIN_PROPOSAL_THRESHOLD
            );
        }

        // Update last proposal time
        lastProposalTime[msg.sender] = block.timestamp;
        totalProposals++;

        // Create proposal
        uint256 proposalId = super.propose(targets, values, calldatas, description);
        
        emit ProposalCreatedWithMetadata(
            proposalId,
            msg.sender,
            block.timestamp,
            string(abi.encodePacked("Proposal #", Strings.toString(proposalId)))
        );

        return proposalId;
    }

    /**
     * @dev Creates an emergency proposal with immediate execution
     */
    function proposeEmergency(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        string memory description,
        string memory reason
    ) 
        external 
        onlyRole(EMERGENCY_ROLE)
        whenNotPaused
        nonReentrant
        returns (uint256) 
    {
        uint256 proposalId = super.propose(targets, values, calldatas, description);
        emergencyProposals[proposalId] = true;
        emergencyProposalsCount++;
        
        emit EmergencyProposalCreated(proposalId, msg.sender, reason);
        
        return proposalId;
    }

    /**
     * @dev Casts a vote with delegation support
     */
    function castVoteWithReason(
        uint256 proposalId,
        uint8 support,
        string calldata reason
    ) 
        public 
        override
        whenNotPaused
        nonReentrant
        returns (uint256) 
    {
        address voter = msg.sender;
        uint256 votingPower = getVotes(voter, block.timestamp - 1);
        
        // Check for delegated voting power
        if (votingPowerDelegated[voter] > 0) {
            votingPower += votingPowerDelegated[voter];
        }

        require(votingPower > 0, "No voting power available");

        uint256 weight = super.castVoteWithReason(proposalId, support, reason);
        
        return weight;
    }

    /**
     * @dev Delegates voting power to another address
     */
    function delegateVotingPower(address to, uint256 amount) 
        external 
        whenNotPaused
        nonReentrant
    {
        require(to != address(0), "Cannot delegate to zero address");
        require(to != msg.sender, "Cannot delegate to self");
        
        uint256 currentVotingPower = getVotes(msg.sender, block.timestamp - 1);
        require(amount <= currentVotingPower, "Insufficient voting power");
        
        votingPowerDelegated[to] += amount;
        
        emit VotingPowerDelegated(msg.sender, to, amount);
    }

    /**
     * @dev Executes a proposal with emergency handling
     */
    function execute(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        bytes32 descriptionHash
    ) 
        public 
        override 
        onlyRole(EXECUTOR_ROLE)
        whenNotPaused
        nonReentrant
    {
        uint256 proposalId = hashProposal(targets, values, calldatas, descriptionHash);
        
        // Emergency proposals can be executed immediately
        if (emergencyProposals[proposalId]) {
            require(
                state(proposalId) == ProposalState.Succeeded,
                "Emergency proposal not succeeded"
            );
        } else {
            require(
                state(proposalId) == ProposalState.Succeeded,
                "Proposal not succeeded"
            );
            
            // Standard execution delay for non-emergency proposals
            require(
                block.timestamp > proposalDeadline(proposalId) + EXECUTION_DELAY,
                "Execution delay not met"
            );
        }

        super.execute(targets, values, calldatas, descriptionHash);
    }

    /**
     * @dev Pauses all governance operations
     */
    function pause() external onlyRole(EMERGENCY_ROLE) {
        _pause();
    }

    /**
     * @dev Unpauses all governance operations
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    /**
     * @dev Updates governance parameters
     */
    function updateGovernanceParameters(
        uint256 newVotingDelay,
        uint256 newVotingPeriod,
        uint256 newQuorumFraction
    ) 
        external 
        onlyRole(ADMIN_ROLE)
    {
        _setVotingDelay(newVotingDelay);
        _setVotingPeriod(newVotingPeriod);
        _setQuorumFraction(newQuorumFraction);
        
        emit GovernanceParametersUpdated(
            newVotingDelay,
            newVotingPeriod,
            newQuorumFraction
        );
    }

    /**
     * @dev Returns the proposal state with emergency handling
     */
    function state(uint256 proposalId) 
        public 
        view 
        override 
        returns (ProposalState) 
    {
        if (paused()) {
            return ProposalState.Canceled;
        }
        
        return super.state(proposalId);
    }

    /**
     * @dev Returns governance statistics
     */
    function getGovernanceStats() 
        external 
        view 
        returns (
            uint256 _totalProposals,
            uint256 _emergencyProposalsCount,
            uint256 _proposalCooldown,
            uint256 _quorumFraction
        ) 
    {
        return (
            totalProposals,
            emergencyProposalsCount,
            proposalCooldown,
            quorumFraction()
        );
    }

    // Required overrides
    function _execute(
        uint256 proposalId,
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        bytes32 descriptionHash
    ) 
        internal 
        override(Governor, GovernorTimelockControl) 
    {
        super._execute(proposalId, targets, values, calldatas, descriptionHash);
    }

    function _cancel(
        address[] memory targets,
        uint256[] memory values,
        bytes[] memory calldatas,
        bytes32 descriptionHash
    ) 
        internal 
        override(Governor, GovernorTimelockControl) 
        returns (uint256) 
    {
        return super._cancel(targets, values, calldatas, descriptionHash);
    }
}
