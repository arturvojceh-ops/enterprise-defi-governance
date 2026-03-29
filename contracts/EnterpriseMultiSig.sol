// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/finance/Address.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/security/Pausable.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Counters.sol";

/**
 * @title EnterpriseMultiSig
 * @dev Enterprise-grade multi-signature wallet with granular controls
 * @notice Implements secure multi-sig functionality for enterprise treasury management
 */
contract EnterpriseMultiSig is 
    AccessControl,
    Pausable,
    ReentrancyGuard
{
    using Address for address payable;
    using Counters for Counters.Counter;

    // Roles
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant SIGNER_ROLE = keccak256("SIGNER_ROLE");
    bytes32 public constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");

    // Transaction structure
    struct Transaction {
        address destination;
        uint256 value;
        bytes data;
        bool executed;
        uint256 numConfirmations;
        mapping(address => bool) isConfirmed;
        uint256 createdAt;
        uint256 executesAt;
        string description;
        address proposer;
    }

    // Configuration
    uint256 public constant REQUIRED_CONFIRMATIONS = 3;
    uint256 public constant MAX_SIGNERS = 5;
    uint256 public constant TIMELOCK_DELAY = 24 hours;
    uint256 public constant MAX_TRANSACTION_VALUE = 1000 ether;

    // State variables
    mapping(uint256 => Transaction) public transactions;
    mapping(address => bool) public isSigner;
    address[] public signers;
    
    Counters.Counter private _transactionIds;
    uint256 public transactionCount;
    uint256 public totalValueTransferred;
    
    // Events
    event TransactionCreated(
        uint256 indexed transactionId,
        address indexed proposer,
        address destination,
        uint256 value,
        bytes data,
        string description
    );
    
    event TransactionConfirmed(
        uint256 indexed transactionId,
        address indexed confirmer
    );
    
    event TransactionExecuted(
        uint256 indexed transactionId,
        address indexed executor,
        address destination,
        uint256 value
    );
    
    event SignerAdded(address indexed signer);
    event SignerRemoved(address indexed signer);
    event SignerReplaced(address indexed oldSigner, address indexed newSigner);

    // Errors
    error InvalidSigner(address signer);
    error SignerAlreadyExists(address signer);
    error MaxSignersReached(uint256 current, uint256 max);
    error InsufficientConfirmations(uint256 current, uint256 required);
    error TransactionAlreadyExecuted(uint256 transactionId);
    error TransactionNotConfirmed(uint256 transactionId);
    error TimeLockNotMet(uint256 currentTime, uint256 executeTime);
    error InvalidTransactionValue(uint256 provided, uint256 max);
    error TransactionDoesNotExist(uint256 transactionId);
    error OnlySigner();
    error ZeroAddress();

    constructor() {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(SIGNER_ROLE, msg.sender);
        _grantRole(EXECUTOR_ROLE, msg.sender);
        
        isSigner[msg.sender] = true;
        signers.push(msg.sender);
    }

    /**
     * @dev Creates a new transaction
     */
    function createTransaction(
        address destination,
        uint256 value,
        bytes calldata data,
        string calldata description
    ) 
        external 
        onlyRole(SIGNER_ROLE)
        whenNotPaused
        nonReentrant
        returns (uint256) 
    {
        if (destination == address(0)) revert ZeroAddress();
        if (value > MAX_TRANSACTION_VALUE) {
            revert InvalidTransactionValue(value, MAX_TRANSACTION_VALUE);
        }
        
        _transactionIds.increment();
        uint256 transactionId = _transactionIds.current();
        
        Transaction storage transaction = transactions[transactionId];
        transaction.destination = destination;
        transaction.value = value;
        transaction.data = data;
        transaction.executed = false;
        transaction.numConfirmations = 0;
        transaction.createdAt = block.timestamp;
        transaction.executesAt = block.timestamp + TIMELOCK_DELAY;
        transaction.description = description;
        transaction.proposer = msg.sender;
        
        transactionCount++;
        
        emit TransactionCreated(
            transactionId,
            msg.sender,
            destination,
            value,
            data,
            description
        );
        
        return transactionId;
    }

    /**
     * @dev Confirms a transaction
     */
    function confirmTransaction(uint256 transactionId) 
        external 
        onlyRole(SIGNER_ROLE)
        whenNotPaused
        nonReentrant
    {
        if (transactionId == 0 || transactionId > _transactionIds.current()) {
            revert TransactionDoesNotExist(transactionId);
        }
        
        Transaction storage transaction = transactions[transactionId];
        if (transaction.executed) revert TransactionAlreadyExecuted(transactionId);
        if (transaction.isConfirmed[msg.sender]) return;
        
        transaction.isConfirmed[msg.sender] = true;
        transaction.numConfirmations++;
        
        emit TransactionConfirmed(transactionId, msg.sender);
    }

    /**
     * @dev Executes a confirmed transaction
     */
    function executeTransaction(uint256 transactionId) 
        external 
        onlyRole(EXECUTOR_ROLE)
        whenNotPaused
        nonReentrant
    {
        if (transactionId == 0 || transactionId > _transactionIds.current()) {
            revert TransactionDoesNotExist(transactionId);
        }
        
        Transaction storage transaction = transactions[transactionId];
        if (transaction.executed) revert TransactionAlreadyExecuted(transactionId);
        if (transaction.numConfirmations < REQUIRED_CONFIRMATIONS) {
            revert InsufficientConfirmations(
                transaction.numConfirmations,
                REQUIRED_CONFIRMATIONS
            );
        }
        if (block.timestamp < transaction.executesAt) {
            revert TimeLockNotMet(block.timestamp, transaction.executesAt);
        }
        
        transaction.executed = true;
        
        (bool success, ) = payable(transaction.destination).call{value: transaction.value}(
            transaction.data
        );
        require(success, "Transaction execution failed");
        
        totalValueTransferred += transaction.value;
        
        emit TransactionExecuted(
            transactionId,
            msg.sender,
            transaction.destination,
            transaction.value
        );
    }

    /**
     * @dev Adds a new signer
     */
    function addSigner(address newSigner) 
        external 
        onlyRole(ADMIN_ROLE)
        whenNotPaused
        nonReentrant
    {
        if (newSigner == address(0)) revert ZeroAddress();
        if (isSigner[newSigner]) revert SignerAlreadyExists(newSigner);
        if (signers.length >= MAX_SIGNERS) {
            revert MaxSignersReached(signers.length, MAX_SIGNERS);
        }
        
        isSigner[newSigner] = true;
        signers.push(newSigner);
        _grantRole(SIGNER_ROLE, newSigner);
        
        emit SignerAdded(newSigner);
    }

    /**
     * @dev Removes a signer
     */
    function removeSigner(address signerToRemove) 
        external 
        onlyRole(ADMIN_ROLE)
        whenNotPaused
        nonReentrant
    {
        if (!isSigner[signerToRemove]) revert InvalidSigner(signerToRemove);
        if (signers.length <= REQUIRED_CONFIRMATIONS) {
            revert InsufficientConfirmations(signers.length, REQUIRED_CONFIRMATIONS);
        }
        
        isSigner[signerToRemove] = false;
        _revokeRole(SIGNER_ROLE, signerToRemove);
        
        // Remove from signers array
        for (uint256 i = 0; i < signers.length; i++) {
            if (signers[i] == signerToRemove) {
                signers[i] = signers[signers.length - 1];
                signers.pop();
                break;
            }
        }
        
        emit SignerRemoved(signerToRemove);
    }

    /**
     * @dev Replaces a signer
     */
    function replaceSigner(address oldSigner, address newSigner) 
        external 
        onlyRole(ADMIN_ROLE)
        whenNotPaused
        nonReentrant
    {
        if (!isSigner[oldSigner]) revert InvalidSigner(oldSigner);
        if (newSigner == address(0)) revert ZeroAddress();
        if (isSigner[newSigner]) revert SignerAlreadyExists(newSigner);
        
        isSigner[oldSigner] = false;
        isSigner[newSigner] = true;
        _revokeRole(SIGNER_ROLE, oldSigner);
        _grantRole(SIGNER_ROLE, newSigner);
        
        // Update signers array
        for (uint256 i = 0; i < signers.length; i++) {
            if (signers[i] == oldSigner) {
                signers[i] = newSigner;
                break;
            }
        }
        
        emit SignerReplaced(oldSigner, newSigner);
    }

    /**
     * @dev Returns transaction details
     */
    function getTransaction(uint256 transactionId) 
        external 
        view 
        returns (
            address destination,
            uint256 value,
            bytes memory data,
            bool executed,
            uint256 numConfirmations,
            uint256 createdAt,
            uint256 executesAt,
            string memory description,
            address proposer
        ) 
    {
        if (transactionId == 0 || transactionId > _transactionIds.current()) {
            revert TransactionDoesNotExist(transactionId);
        }
        
        Transaction storage transaction = transactions[transactionId];
        return (
            transaction.destination,
            transaction.value,
            transaction.data,
            transaction.executed,
            transaction.numConfirmations,
            transaction.createdAt,
            transaction.executesAt,
            transaction.description,
            transaction.proposer
        );
    }

    /**
     * @dev Returns confirmation status for a transaction
     */
    function isTransactionConfirmed(uint256 transactionId, address signer) 
        external 
        view 
        returns (bool) 
    {
        if (transactionId == 0 || transactionId > _transactionIds.current()) {
            revert TransactionDoesNotExist(transactionId);
        }
        
        return transactions[transactionId].isConfirmed[signer];
    }

    /**
     * @dev Returns all signers
     */
    function getSigners() external view returns (address[] memory) {
        return signers;
    }

    /**
     * @dev Returns multi-sig statistics
     */
    function getMultiSigStats() 
        external 
        view 
        returns (
            uint256 _transactionCount,
            uint256 _totalValueTransferred,
            uint256 _signerCount,
            uint256 _requiredConfirmations
        ) 
    {
        return (
            transactionCount,
            totalValueTransferred,
            signers.length,
            REQUIRED_CONFIRMATIONS
        );
    }

    /**
     * @dev Pauses all multi-sig operations
     */
    function pause() external onlyRole(ADMIN_ROLE) {
        _pause();
    }

    /**
     * @dev Unpauses all multi-sig operations
     */
    function unpause() external onlyRole(ADMIN_ROLE) {
        _unpause();
    }

    /**
     * @dev Allows the contract to receive ETH
     */
    receive() external payable {
        // Accept ETH transfers
    }

    /**
     * @dev Allows the contract to receive ETH
     */
    fallback() external payable {
        // Accept ETH transfers
    }
}
