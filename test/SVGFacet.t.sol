// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../contracts/interfaces/IDiamondCut.sol";
import "../contracts/facets/DiamondCutFacet.sol";
import "../contracts/facets/DiamondLoupeFacet.sol";
import "../contracts/facets/OwnershipFacet.sol";
import "../contracts/facets/ERC721Facet.sol";
import "../contracts/facets/ERC20Facet.sol";
import "../contracts/facets/SVGFacet.sol";
import "../contracts/upgradeInitializers/DiamondInit.sol";
import "../contracts/Diamond.sol";

import "./helpers/DiamondUpgradeHelper.sol";

contract SVGFacetTest is DiamondUpgradeHelper {
    Diamond diamond;
    DiamondCutFacet dCutFacet;
    DiamondInit diamondInit;

    ERC721Facet erc721;
    ERC20Facet erc20;
    SVGFacet svg;

    address owner;
    address user1 = address(0x1);

    function setUp() public {
        owner = address(this);

        dCutFacet = new DiamondCutFacet();
        diamond = new Diamond(owner, address(dCutFacet), "DiamondNFT", "DNFT", "DiamondToken", "DTK", 18, 10e18, 1e15, 1);
        diamondInit = new DiamondInit();

        address[] memory addAddrs = new address[](5);
        addAddrs[0] = address(new DiamondLoupeFacet());
        addAddrs[1] = address(new OwnershipFacet());
        addAddrs[2] = address(new ERC721Facet());
        addAddrs[3] = address(new ERC20Facet());
        addAddrs[4] = address(new SVGFacet());

        string[] memory names = new string[](5);
        names[0] = "DiamondLoupeFacet";
        names[1] = "OwnershipFacet";
        names[2] = "ERC721Facet";
        names[3] = "ERC20Facet";
        names[4] = "SVGFacet";

        IDiamondCut.FacetCut[] memory cuts = buildAddCutsByNames(addAddrs, names);
        executeDiamondCut(
            IDiamondCut(address(diamond)),
            cuts,
            address(diamondInit),
            abi.encodeWithSelector(DiamondInit.init.selector)
        );

        erc721 = ERC721Facet(address(diamond));
        erc20 = ERC20Facet(address(diamond));
        svg = SVGFacet(address(diamond));
    }

    // ==================== SVG Generation ====================

    function testGetSVGReturnsSVG() public {
        erc721.mintTo(user1, 1);

        string memory rawSvg = svg.getSVG(1);
        // Should start with <svg
        assertTrue(_startsWith(rawSvg, "<svg"));
        // Should contain the token ID
        assertTrue(_contains(rawSvg, "#1"));
    }

    function testGetTokenURIReturnsDataURI() public {
        erc721.mintTo(user1, 1);

        string memory uri = svg.getTokenURI(1);
        // Should be a base64-encoded data URI
        assertTrue(_startsWith(uri, "data:application/json;base64,"));
    }

    function testTokenURIMatchesSVGFacet() public {
        erc721.mintTo(user1, 1);

        string memory erc721URI = erc721.tokenURI(1);
        string memory svgURI = svg.getTokenURI(1);

        assertEq(keccak256(bytes(erc721URI)), keccak256(bytes(svgURI)));
    }

    function testGetSVGRevertsNonexistentToken() public {
        vm.expectRevert("LibSVG: nonexistent token");
        svg.getSVG(999);
    }

    // ==================== Mint Price ====================

    function testSetMintPrice() public {
        svg.setMintPrice(20e18);
        assertEq(svg.getMintPrice(), 20e18);
    }

    function testSetMintPriceRevertsNonOwner() public {
        vm.prank(user1);
        vm.expectRevert(LibDiamond.NotDiamondOwner.selector);
        svg.setMintPrice(20e18);
    }

    function testInitialMintPrice() public {
        assertEq(svg.getMintPrice(), 10e18);
    }

    // ==================== Public Mint with ERC20 ====================

    function testPublicMint() public {
        // Give user1 ERC20 tokens via faucet
        vm.prank(user1);
        erc20.faucetMint(); // 100 tokens

        // Mint NFT (costs 10 tokens)
        vm.prank(user1);
        erc721.mint();

        // Should own token #1 (nextTokenId starts at 1)
        assertEq(erc721.ownerOf(1), user1);
        assertEq(erc20.erc20BalanceOf(user1), 90e18); // 100 - 10
        assertEq(erc721.totalSupply(), 1);
    }

    function testPublicMintAutoIncrements() public {
        erc20.mint(user1, 100e18);

        vm.prank(user1);
        erc721.mint();

        vm.prank(user1);
        erc721.mint();

        assertEq(erc721.ownerOf(1), user1);
        assertEq(erc721.ownerOf(2), user1);
        assertEq(erc721.totalSupply(), 2);
    }

    function testPublicMintRevertsInsufficientERC20() public {
        // user1 has 0 tokens
        vm.prank(user1);
        vm.expectRevert();
        erc721.mint();
    }

    function testMintedNFTHasGenerativeSVG() public {
        erc20.mint(user1, 100e18);

        vm.prank(user1);
        erc721.mint();

        // tokenURI should return valid data URI
        string memory uri = erc721.tokenURI(1);
        assertTrue(_startsWith(uri, "data:application/json;base64,"));

        // SVG should contain the token ID
        string memory rawSvg = svg.getSVG(1);
        assertTrue(_contains(rawSvg, "#1"));
    }

    // ==================== Helpers ====================

    function _startsWith(string memory str, string memory prefix) internal pure returns (bool) {
        bytes memory strBytes = bytes(str);
        bytes memory prefixBytes = bytes(prefix);
        if (prefixBytes.length > strBytes.length) return false;
        for (uint256 i = 0; i < prefixBytes.length; i++) {
            if (strBytes[i] != prefixBytes[i]) return false;
        }
        return true;
    }

    function _contains(string memory str, string memory substr) internal pure returns (bool) {
        bytes memory strBytes = bytes(str);
        bytes memory subBytes = bytes(substr);
        if (subBytes.length > strBytes.length) return false;
        for (uint256 i = 0; i <= strBytes.length - subBytes.length; i++) {
            bool found = true;
            for (uint256 j = 0; j < subBytes.length; j++) {
                if (strBytes[i + j] != subBytes[j]) {
                    found = false;
                    break;
                }
            }
            if (found) return true;
        }
        return false;
    }
}
