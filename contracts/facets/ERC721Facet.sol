// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "../libraries/LibAppStorage.sol";
import {LibDiamond} from "../libraries/LibDiamond.sol";
import {LibERC20} from "../libraries/LibERC20.sol";
import {LibSVG} from "../libraries/LibSVG.sol";
import {IERC721, IERC721Receiver} from "../interfaces/IERC721.sol";

contract ERC721Facet is IERC721 {

    function name() external view returns (string memory) {
        return LibAppStorage.appStorage().name;
    }

    function symbol() external view returns (string memory) {
        return LibAppStorage.appStorage().symbol;
    }

    function totalSupply() external view returns (uint256) {
        return LibAppStorage.appStorage().totalSupply;
    }

    function tokenURI(uint256 tokenId) external view returns (string memory) {
        return LibSVG.buildTokenURI(tokenId);
    }

    function balanceOf(address owner) external view override returns (uint256) {
        require(owner != address(0), "ERC721: balance query for zero address");
        return LibAppStorage.appStorage().balances[owner];
    }

    function ownerOf(uint256 tokenId) external view override returns (address) {
        address owner = LibAppStorage.appStorage().owners[tokenId];
        require(owner != address(0), "ERC721: owner query for nonexistent token");
        return owner;
    }

    function getApproved(uint256 tokenId) external view override returns (address) {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.owners[tokenId] != address(0), "ERC721: approved query for nonexistent token");
        return s.tokenApprovals[tokenId];
    }

    function isApprovedForAll(address owner, address operator) external view override returns (bool) {
        return LibAppStorage.appStorage().operatorApprovals[owner][operator];
    }

    // ── Write functions ──

    function approve(address to, uint256 tokenId) external override {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        address owner = s.owners[tokenId];
        require(owner != address(0), "ERC721: approval for nonexistent token");
        require(to != owner, "ERC721: approval to current owner");
        require(
            msg.sender == owner || s.operatorApprovals[owner][msg.sender],
            "ERC721: approve caller is not owner nor approved for all"
        );
        s.tokenApprovals[tokenId] = to;
        emit Approval(owner, to, tokenId);
    }

    function setApprovalForAll(address operator, bool approved) external override {
        require(operator != msg.sender, "ERC721: approve to caller");
        LibAppStorage.appStorage().operatorApprovals[msg.sender][operator] = approved;
        emit ApprovalForAll(msg.sender, operator, approved);
    }

    function transferFrom(address from, address to, uint256 tokenId) public override {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(_isApprovedOrOwner(s, msg.sender, tokenId), "ERC721: caller is not owner nor approved");
        _transfer(s, from, to, tokenId);
    }

    function safeTransferFrom(address from, address to, uint256 tokenId) external override {
        safeTransferFrom(from, to, tokenId, "");
    }

    function safeTransferFrom(address from, address to, uint256 tokenId, bytes memory data) public override {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(_isApprovedOrOwner(s, msg.sender, tokenId), "ERC721: caller is not owner nor approved");
        _transfer(s, from, to, tokenId);
        require(
            _checkOnERC721Received(from, to, tokenId, data),
            "ERC721: transfer to non ERC721Receiver implementer"
        );
    }

    // ── Public mint — pays mintPrice in ERC20, assigns random traits ──

    function mint() external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.mintPrice > 0, "ERC721: mint price not set");

        // Pay mint price in ERC20 (sent to diamond)
        LibERC20._transferERC20(msg.sender, address(this), s.mintPrice);

        uint256 tokenId = s.nextTokenId;
        s.nextTokenId += 1;

        _mint(s, msg.sender, tokenId);
        _assignTraits(s, tokenId);
    }

    // ── Owner-only mint — multisig can mint to any address ──

    function mintTo(address to, uint256 tokenId) external {
        LibDiamond.enforceIsContractOwner();
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        _mint(s, to, tokenId);
        _assignTraits(s, tokenId);

        // Keep nextTokenId ahead of manually assigned IDs
        if (tokenId >= s.nextTokenId) {
            s.nextTokenId = tokenId + 1;
        }
    }

    function burn(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(_isApprovedOrOwner(s, msg.sender, tokenId), "ERC721: caller is not owner nor approved");
        _burn(s, tokenId);
    }

    // ── Internal Helpers ──

    function _assignTraits(LibAppStorage.AppStorage storage s, uint256 tokenId) internal {
        uint256 seed = uint256(keccak256(abi.encodePacked(tokenId, msg.sender, block.timestamp, block.prevrandao)));
        s.nftTraits[tokenId] = LibAppStorage.NFTTraits({
            background: uint8(seed % 10),
            body: uint8((seed >> 8) % 10),
            accessory: uint8((seed >> 16) % 10),
            pattern: uint8((seed >> 24) % 10),
            colorScheme: uint8((seed >> 32) % 10)
        });
    }

    function _isApprovedOrOwner(
        LibAppStorage.AppStorage storage s,
        address spender,
        uint256 tokenId
    ) internal view returns (bool) {
        address owner = s.owners[tokenId];
        require(owner != address(0), "ERC721: operator query for nonexistent token");
        return (spender == owner || s.tokenApprovals[tokenId] == spender || s.operatorApprovals[owner][spender]);
    }

    function _transfer(
        LibAppStorage.AppStorage storage s,
        address from,
        address to,
        uint256 tokenId
    ) internal {
        require(s.owners[tokenId] == from, "ERC721: transfer from incorrect owner");
        require(to != address(0), "ERC721: transfer to zero address");
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Idle, "ERC721: token not idle");

        // Clear approvals
        delete s.tokenApprovals[tokenId];

        s.balances[from] -= 1;
        s.balances[to] += 1;
        s.owners[tokenId] = to;

        emit Transfer(from, to, tokenId);
    }

    function _mint(LibAppStorage.AppStorage storage s, address to, uint256 tokenId) internal {
        require(to != address(0), "ERC721: mint to zero address");
        require(s.owners[tokenId] == address(0), "ERC721: token already minted");

        s.balances[to] += 1;
        s.owners[tokenId] = to;
        s.totalSupply += 1;
        s.allTokensIndex[tokenId] = s.allTokens.length;
        s.allTokens.push(tokenId);

        emit Transfer(address(0), to, tokenId);
    }

    function _burn(LibAppStorage.AppStorage storage s, uint256 tokenId) internal {
        address owner = s.owners[tokenId];
        require(owner != address(0), "ERC721: burn of nonexistent token");
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Idle, "ERC721: token not idle");

        // Clear approvals
        delete s.tokenApprovals[tokenId];

        s.balances[owner] -= 1;
        delete s.owners[tokenId];
        s.totalSupply -= 1;

        // Remove from allTokens array
        uint256 lastIndex = s.allTokens.length - 1;
        uint256 tokenIndex = s.allTokensIndex[tokenId];
        if (tokenIndex != lastIndex) {
            uint256 lastTokenId = s.allTokens[lastIndex];
            s.allTokens[tokenIndex] = lastTokenId;
            s.allTokensIndex[lastTokenId] = tokenIndex;
        }
        s.allTokens.pop();
        delete s.allTokensIndex[tokenId];

        // Clear traits
        delete s.nftTraits[tokenId];

        emit Transfer(owner, address(0), tokenId);
    }

    function _checkOnERC721Received(
        address from,
        address to,
        uint256 tokenId,
        bytes memory data
    ) internal returns (bool) {
        if (to.code.length == 0) {
            return true;
        }
        try IERC721Receiver(to).onERC721Received(msg.sender, from, tokenId, data) returns (bytes4 retval) {
            return retval == IERC721Receiver.onERC721Received.selector;
        } catch (bytes memory reason) {
            if (reason.length == 0) {
                revert("ERC721: transfer to non ERC721Receiver implementer");
            } else {
                assembly {
                    revert(add(32, reason), mload(reason))
                }
            }
        }
    }
}
