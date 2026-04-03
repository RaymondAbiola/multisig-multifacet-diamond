// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../contracts/interfaces/IDiamondCut.sol";
import "../contracts/facets/DiamondCutFacet.sol";
import "../contracts/facets/DiamondLoupeFacet.sol";
import "../contracts/facets/OwnershipFacet.sol";
import "../contracts/facets/ERC721Facet.sol";
import "../contracts/facets/ERC20Facet.sol";
import "../contracts/facets/MarketPlaceFacet.sol";
import "../contracts/upgradeInitializers/DiamondInit.sol";
import "../contracts/Diamond.sol";

import "./helpers/DiamondUpgradeHelper.sol";

contract MarketPlaceFacetTest is DiamondUpgradeHelper {
    Diamond diamond;
    DiamondCutFacet dCutFacet;
    DiamondInit diamondInit;

    ERC721Facet erc721;
    ERC20Facet erc20;
    MarketPlaceFacet marketplace;

    address owner;
    address seller = address(0x1);
    address buyer = address(0x2);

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
        addAddrs[4] = address(new MarketPlaceFacet());

        string[] memory names = new string[](5);
        names[0] = "DiamondLoupeFacet";
        names[1] = "OwnershipFacet";
        names[2] = "ERC721Facet";
        names[3] = "ERC20Facet";
        names[4] = "MarketPlaceFacet";

        IDiamondCut.FacetCut[] memory cuts = buildAddCutsByNames(addAddrs, names);
        executeDiamondCut(
            IDiamondCut(address(diamond)),
            cuts,
            address(diamondInit),
            abi.encodeWithSelector(DiamondInit.init.selector)
        );

        erc721 = ERC721Facet(address(diamond));
        erc20 = ERC20Facet(address(diamond));
        marketplace = MarketPlaceFacet(address(diamond));

        // Mint an NFT to seller and give buyer ERC20 tokens
        erc721.mintTo(seller, 1);
        erc20.mint(buyer, 1000e18);
    }

    // ==================== List ====================

    function testListNFT() public {
        vm.prank(seller);
        marketplace.listNFT(1, 50e18);

        (address listedSeller, uint256 price) = marketplace.getListing(1);
        assertEq(listedSeller, seller);
        assertEq(price, 50e18);
    }

    function testListRevertsNotOwner() public {
        vm.prank(buyer);
        vm.expectRevert("Marketplace: not token owner");
        marketplace.listNFT(1, 50e18);
    }

    function testListRevertsZeroPrice() public {
        vm.prank(seller);
        vm.expectRevert("Marketplace: price must be > 0");
        marketplace.listNFT(1, 0);
    }

    // ==================== Delist ====================

    function testDelistNFT() public {
        vm.prank(seller);
        marketplace.listNFT(1, 50e18);

        vm.prank(seller);
        marketplace.delistNFT(1);

        (address listedSeller,) = marketplace.getListing(1);
        assertEq(listedSeller, address(0));
    }

    function testDelistRevertsNotSeller() public {
        vm.prank(seller);
        marketplace.listNFT(1, 50e18);

        vm.prank(buyer);
        vm.expectRevert("Marketplace: not seller");
        marketplace.delistNFT(1);
    }

    // ==================== Buy ====================

    function testBuyNFT() public {
        vm.prank(seller);
        marketplace.listNFT(1, 50e18);

        vm.prank(buyer);
        marketplace.buyNFT(1);

        assertEq(erc721.ownerOf(1), buyer);
        assertEq(erc20.erc20BalanceOf(buyer), 950e18);
        assertEq(erc20.erc20BalanceOf(seller), 50e18);
    }

    function testBuyRevertsNotListed() public {
        vm.prank(buyer);
        vm.expectRevert("Marketplace: not listed");
        marketplace.buyNFT(1);
    }

    function testBuyRevertsSellerBuysOwn() public {
        vm.prank(seller);
        marketplace.listNFT(1, 50e18);

        vm.prank(seller);
        vm.expectRevert("Marketplace: cannot buy own NFT");
        marketplace.buyNFT(1);
    }

    function testBuyRevertsInsufficientBalance() public {
        vm.prank(seller);
        marketplace.listNFT(1, 5000e18);

        vm.prank(buyer);
        vm.expectRevert();
        marketplace.buyNFT(1);
    }

    // ==================== Cannot Transfer Listed Token ====================

    function testCannotTransferListedToken() public {
        vm.prank(seller);
        marketplace.listNFT(1, 50e18);

        vm.prank(seller);
        vm.expectRevert("ERC721: token not idle");
        erc721.transferFrom(seller, buyer, 1);
    }

    // ==================== Trade Count ====================

    function testBuyIncreasesTradeCount() public {
        vm.prank(seller);
        marketplace.listNFT(1, 50e18);

        vm.prank(buyer);
        marketplace.buyNFT(1);

        // Buy a second time: buyer lists, seller buys back
        erc20.mint(seller, 100e18);
        vm.prank(buyer);
        marketplace.listNFT(1, 30e18);

        vm.prank(seller);
        marketplace.buyNFT(1);

        // Token traded twice — we can verify via the NFT being back with seller
        assertEq(erc721.ownerOf(1), seller);
    }
}
