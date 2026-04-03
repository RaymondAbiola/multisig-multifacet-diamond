// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "./LibAppStorage.sol";

library LibERC20 {

    event Transfer(address indexed from, address indexed to, uint256 value);

    error ERC20InsufficientBalance(address from, uint256 balance, uint256 needed);
    error ERC20TransferToZeroAddress();
    error ERC20MintToZeroAddress();

    function _mintERC20(address to, uint256 amount) internal {
        if (to == address(0)) revert ERC20MintToZeroAddress();
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        s.erc20TotalSupply += amount;
        s.erc20Balances[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function _transferERC20(address from, address to, uint256 amount) internal {
        if (to == address(0)) revert ERC20TransferToZeroAddress();
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        uint256 fromBalance = s.erc20Balances[from];
        if (fromBalance < amount) revert ERC20InsufficientBalance(from, fromBalance, amount);
        unchecked {
            s.erc20Balances[from] = fromBalance - amount;
        }
        s.erc20Balances[to] += amount;
        emit Transfer(from, to, amount);
    }
}
