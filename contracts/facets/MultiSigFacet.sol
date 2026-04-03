// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

/// @title MultiSig - Standalone m-of-n multisig wallet (NOT a diamond facet)
/// @notice Deploy separately, then call transferOwnership(thisAddress) on the diamond
contract MultiSig {

    event TransactionSubmitted(uint256 indexed txId, address indexed submitter, address indexed to, bytes data);
    event TransactionConfirmed(uint256 indexed txId, address indexed signer);
    event ConfirmationRevoked(uint256 indexed txId, address indexed signer);
    event TransactionExecuted(uint256 indexed txId);
    event SignerAdded(address indexed signer);
    event SignerRemoved(address indexed signer);
    event ThresholdChanged(uint256 newThreshold);

    struct Transaction {
        address to;
        bytes data;
        bool executed;
        uint256 confirmations;
    }

    address[] public signers;
    mapping(address => bool) public isSigner;
    uint256 public threshold;

    Transaction[] public transactions;
    // txId => signer => confirmed
    mapping(uint256 => mapping(address => bool)) public isConfirmed;

    modifier onlySigner() {
        require(isSigner[msg.sender], "MultiSig: not a signer");
        _;
    }

    modifier onlySelf() {
        require(msg.sender == address(this), "MultiSig: must be called via multisig transaction");
        _;
    }

    modifier txExists(uint256 txId) {
        require(txId < transactions.length, "MultiSig: tx does not exist");
        _;
    }

    modifier notExecuted(uint256 txId) {
        require(!transactions[txId].executed, "MultiSig: tx already executed");
        _;
    }

    constructor(address[] memory _signers, uint256 _threshold) {
        require(_signers.length > 0, "MultiSig: need at least one signer");
        require(_threshold > 0 && _threshold <= _signers.length, "MultiSig: invalid threshold");

        for (uint256 i = 0; i < _signers.length; i++) {
            address signer = _signers[i];
            require(signer != address(0), "MultiSig: zero address signer");
            require(!isSigner[signer], "MultiSig: duplicate signer");
            isSigner[signer] = true;
            signers.push(signer);
        }
        threshold = _threshold;
    }

    function submitTransaction(address _to, bytes calldata _data) external onlySigner returns (uint256 txId) {
        txId = transactions.length;
        transactions.push(Transaction({
            to: _to,
            data: _data,
            executed: false,
            confirmations: 0
        }));
        emit TransactionSubmitted(txId, msg.sender, _to, _data);
    }

    function confirmTransaction(uint256 txId) external onlySigner txExists(txId) notExecuted(txId) {
        require(!isConfirmed[txId][msg.sender], "MultiSig: already confirmed");
        isConfirmed[txId][msg.sender] = true;
        transactions[txId].confirmations += 1;
        emit TransactionConfirmed(txId, msg.sender);
    }

    function revokeConfirmation(uint256 txId) external onlySigner txExists(txId) notExecuted(txId) {
        require(isConfirmed[txId][msg.sender], "MultiSig: not confirmed");
        isConfirmed[txId][msg.sender] = false;
        transactions[txId].confirmations -= 1;
        emit ConfirmationRevoked(txId, msg.sender);
    }

    function executeTransaction(uint256 txId) external onlySigner txExists(txId) notExecuted(txId) {
        Transaction storage txn = transactions[txId];
        require(txn.confirmations >= threshold, "MultiSig: not enough confirmations");

        txn.executed = true;

        (bool success, bytes memory result) = txn.to.call(txn.data);
        if (!success) {
            if (result.length > 0) {
                assembly {
                    revert(add(32, result), mload(result))
                }
            } else {
                revert("MultiSig: transaction failed");
            }
        }

        emit TransactionExecuted(txId);
    }

    // ── Self-governance functions (called via multisig transaction to address(this)) ──

    function addSigner(address _signer) external onlySelf {
        require(_signer != address(0), "MultiSig: zero address");
        require(!isSigner[_signer], "MultiSig: already a signer");
        isSigner[_signer] = true;
        signers.push(_signer);
        emit SignerAdded(_signer);
    }

    function removeSigner(address _signer) external onlySelf {
        require(isSigner[_signer], "MultiSig: not a signer");
        require(signers.length - 1 >= threshold, "MultiSig: would break threshold");

        isSigner[_signer] = false;

        // Remove from array by swapping with last
        for (uint256 i = 0; i < signers.length; i++) {
            if (signers[i] == _signer) {
                signers[i] = signers[signers.length - 1];
                signers.pop();
                break;
            }
        }
        emit SignerRemoved(_signer);
    }

    function changeThreshold(uint256 _threshold) external onlySelf {
        require(_threshold > 0 && _threshold <= signers.length, "MultiSig: invalid threshold");
        threshold = _threshold;
        emit ThresholdChanged(_threshold);
    }

    // ── View functions ──

    function getSigners() external view returns (address[] memory) {
        return signers;
    }

    function getTransactionCount() external view returns (uint256) {
        return transactions.length;
    }

    function getTransaction(uint256 txId) external view txExists(txId) returns (
        address to,
        bytes memory data,
        bool executed,
        uint256 confirmations
    ) {
        Transaction storage txn = transactions[txId];
        return (txn.to, txn.data, txn.executed, txn.confirmations);
    }

    receive() external payable {}
}
