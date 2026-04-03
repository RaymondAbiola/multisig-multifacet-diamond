// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "../libraries/LibAppStorage.sol";
import {LibDiamond} from "../libraries/LibDiamond.sol";
import {LibSVG} from "../libraries/LibSVG.sol";

contract SVGFacet {

    function getSVG(uint256 tokenId) external view returns (string memory) {
        return LibSVG.buildRawSVG(tokenId);
    }

    function getTokenURI(uint256 tokenId) external view returns (string memory) {
        return LibSVG.buildTokenURI(tokenId);
    }

    function setMintPrice(uint256 price) external {
        LibDiamond.enforceIsContractOwner();
        LibAppStorage.appStorage().mintPrice = price;
    }

    function getMintPrice() external view returns (uint256) {
        return LibAppStorage.appStorage().mintPrice;
    }
}
