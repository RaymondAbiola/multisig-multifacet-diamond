// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "../libraries/LibAppStorage.sol";
import {LibDiamond} from "../libraries/LibDiamond.sol";
import {LibERC20} from "../libraries/LibERC20.sol";

contract ERC20Facet {

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    uint256 constant FAUCET_AMOUNT = 100e18;
    uint256 constant FAUCET_COOLDOWN = 24 hours;

    // View functions were Prefixed to avoid selector collision with ERC721Facet

    function erc20Name() external view returns (string memory) {
        return LibAppStorage.appStorage().erc20Name;
    }

    function erc20Symbol() external view returns (string memory) {
        return LibAppStorage.appStorage().erc20Symbol;
    }

    function erc20Decimals() external view returns (uint8) {
        return LibAppStorage.appStorage().erc20Decimals;
    }

    function erc20TotalSupply() external view returns (uint256) {
        return LibAppStorage.appStorage().erc20TotalSupply;
    }

    function erc20BalanceOf(address account) external view returns (uint256) {
        return LibAppStorage.appStorage().erc20Balances[account];
    }

    function erc20Allowance(address owner, address spender) external view returns (uint256) {
        return LibAppStorage.appStorage().erc20Allowances[owner][spender];
    }

    function erc20Transfer(address to, uint256 value) external returns (bool) {
        LibERC20._transferERC20(msg.sender, to, value);
        return true;
    }

    function erc20Approve(address spender, uint256 value) external returns (bool) {
        require(spender != address(0), "ERC20: approve to zero address");
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        s.erc20Allowances[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function erc20TransferFrom(address from, address to, uint256 value) external returns (bool) {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        uint256 currentAllowance = s.erc20Allowances[from][msg.sender];
        if (currentAllowance != type(uint256).max) {
            require(currentAllowance >= value, "ERC20: insufficient allowance");
            unchecked {
                s.erc20Allowances[from][msg.sender] = currentAllowance - value;
            }
        }
        LibERC20._transferERC20(from, to, value);
        return true;
    }

    // Faucet mint — anyone can claim 100 tokens every 24 hours

    function faucetMint() external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        uint256 lastClaim = s.lastFaucetClaim[msg.sender];
        require(
            lastClaim == 0 || block.timestamp - lastClaim >= FAUCET_COOLDOWN,
            "ERC20: faucet cooldown not elapsed"
        );
        s.lastFaucetClaim[msg.sender] = block.timestamp;
        LibERC20._mintERC20(msg.sender, FAUCET_AMOUNT);
    }

    // Owner mint — multisig mints for staking rewards, airdrops, etc.

    function mint(address to, uint256 amount) external {
        LibDiamond.enforceIsContractOwner();
        LibERC20._mintERC20(to, amount);
    }
}
