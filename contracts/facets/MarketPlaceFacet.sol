// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "../libraries/LibAppStorage.sol";
import {LibERC20} from "../libraries/LibERC20.sol";

contract MarketPlaceFacet {

    event NFTListed(uint256 indexed tokenId, address indexed seller, uint256 price);
    event NFTDelisted(uint256 indexed tokenId, address indexed seller);
    event NFTSold(uint256 indexed tokenId, address indexed seller, address indexed buyer, uint256 price);

    function listNFT(uint256 tokenId, uint256 price) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.owners[tokenId] == msg.sender, "Marketplace: not token owner");
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Idle, "Marketplace: token not idle");
        require(price > 0, "Marketplace: price must be > 0");

        s.tokenStatus[tokenId] = LibAppStorage.TokenStatus.Listed;
        s.listings[tokenId] = LibAppStorage.Listing({
            seller: msg.sender,
            price: price
        });

        emit NFTListed(tokenId, msg.sender, price);
    }

    function delistNFT(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Listed, "Marketplace: not listed");
        require(s.listings[tokenId].seller == msg.sender, "Marketplace: not seller");

        s.tokenStatus[tokenId] = LibAppStorage.TokenStatus.Idle;
        delete s.listings[tokenId];

        emit NFTDelisted(tokenId, msg.sender);
    }

    function buyNFT(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Listed, "Marketplace: not listed");

        LibAppStorage.Listing memory listing = s.listings[tokenId];
        require(msg.sender != listing.seller, "Marketplace: cannot buy own NFT");

        // Transfer ERC20 payment from buyer to seller
        LibERC20._transferERC20(msg.sender, listing.seller, listing.price);

        // Transfer NFT from seller to buyer
        s.owners[tokenId] = msg.sender;
        s.balances[listing.seller] -= 1;
        s.balances[msg.sender] += 1;
        delete s.tokenApprovals[tokenId];

        // Increment trade count for dynamic SVG
        s.tradeCount[tokenId] += 1;

        // Clear listing
        s.tokenStatus[tokenId] = LibAppStorage.TokenStatus.Idle;
        delete s.listings[tokenId];

        emit NFTSold(tokenId, listing.seller, msg.sender, listing.price);
    }

    function getListing(uint256 tokenId) external view returns (address seller, uint256 price) {
        LibAppStorage.Listing storage listing = LibAppStorage.appStorage().listings[tokenId];
        return (listing.seller, listing.price);
    }
}
