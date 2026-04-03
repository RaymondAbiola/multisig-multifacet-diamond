// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../contracts/interfaces/IDiamondCut.sol";
import "../contracts/interfaces/IERC721.sol";
import "../contracts/facets/DiamondCutFacet.sol";
import "../contracts/facets/DiamondLoupeFacet.sol";
import "../contracts/facets/OwnershipFacet.sol";
import "../contracts/facets/ERC721Facet.sol";
import "../contracts/upgradeInitializers/DiamondInit.sol";
import "../contracts/Diamond.sol";

import "./helpers/DiamondUpgradeHelper.sol";

// Mock receiver that accepts ERC721 tokens
contract ERC721ReceiverMock is IERC721Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}

// Mock receiver that rejects ERC721 tokens
contract ERC721ReceiverRejectMock is IERC721Receiver {
    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        return bytes4(0xdeadbeef);
    }
}

// Contract without onERC721Received (not a receiver)
contract NonReceiverMock {}

contract ERC721FacetTest is DiamondUpgradeHelper {
    Diamond diamond;
    DiamondCutFacet dCutFacet;
    DiamondLoupeFacet dLoupe;
    OwnershipFacet ownerF;
    ERC721Facet erc721Facet;
    DiamondInit diamondInit;

    // Cast diamond address as ERC721Facet for convenience
    ERC721Facet erc721;

    address owner;
    address user1 = address(0x1);
    address user2 = address(0x2);
    address operator = address(0x3);

    function setUp() public {
        owner = address(this);

        // Deploy facets
        dCutFacet = new DiamondCutFacet();
    diamond = new Diamond(owner, address(dCutFacet), "DiamondNFT", "DNFT", "DiamondToken", "DTK", 18, 10e18, 1e15, 1);
        dLoupe = new DiamondLoupeFacet();
        ownerF = new OwnershipFacet();
        erc721Facet = new ERC721Facet();
        diamondInit = new DiamondInit();

        // Build cuts for loupe, ownership, and ERC721
        address[] memory addAddrs = new address[](3);
        addAddrs[0] = address(dLoupe);
        addAddrs[1] = address(ownerF);
        addAddrs[2] = address(erc721Facet);

        string[] memory names = new string[](3);
        names[0] = "DiamondLoupeFacet";
        names[1] = "OwnershipFacet";
        names[2] = "ERC721Facet";

        IDiamondCut.FacetCut[] memory cuts = buildAddCutsByNames(addAddrs, names);

        // Execute diamond cut with init to set up ERC721 name/symbol + ERC165 interfaces
        executeDiamondCut(
            IDiamondCut(address(diamond)),
            cuts,
            address(diamondInit),
            abi.encodeWithSelector(DiamondInit.init.selector)
        );

        erc721 = ERC721Facet(address(diamond));
    }

    // ==================== Initialization Tests ====================

    function testName() public {
        assertEq(erc721.name(), "DiamondNFT");
    }

    function testSymbol() public {
        assertEq(erc721.symbol(), "DNFT");
    }

    function testInitialTotalSupply() public {
        assertEq(erc721.totalSupply(), 0);
    }

    function testSupportsERC721Interface() public {
        DiamondLoupeFacet loupe = DiamondLoupeFacet(address(diamond));
        assertTrue(loupe.supportsInterface(type(IERC721).interfaceId));
    }

    function testSupportsERC165Interface() public {
        DiamondLoupeFacet loupe = DiamondLoupeFacet(address(diamond));
        assertTrue(loupe.supportsInterface(0x01ffc9a7)); // ERC165 interface ID
    }

    // ==================== Minting Tests ====================

    function testMintTo() public {
        erc721.mintTo(user1, 1);

        assertEq(erc721.ownerOf(1), user1);
        assertEq(erc721.balanceOf(user1), 1);
        assertEq(erc721.totalSupply(), 1);
    }

    function testMintMultipleTokens() public {
        erc721.mintTo(user1, 1);
        erc721.mintTo(user1, 2);
        erc721.mintTo(user2, 3);

        assertEq(erc721.balanceOf(user1), 2);
        assertEq(erc721.balanceOf(user2), 1);
        assertEq(erc721.totalSupply(), 3);
    }

    function testMintEmitsTransferEvent() public {
        vm.expectEmit(true, true, true, true);
        emit IERC721.Transfer(address(0), user1, 1);
        erc721.mintTo(user1, 1);
    }

    function testMintRevertsForZeroAddress() public {
        vm.expectRevert("ERC721: mint to zero address");
        erc721.mintTo(address(0), 1);
    }

    function testMintRevertsForDuplicateTokenId() public {
        erc721.mintTo(user1, 1);
        vm.expectRevert("ERC721: token already minted");
        erc721.mintTo(user2, 1);
    }

    function testMintRevertsForNonOwner() public {
        vm.prank(user1);
        vm.expectRevert(LibDiamond.NotDiamondOwner.selector);
        erc721.mintTo(user1, 1);
    }

    // ==================== Burn Tests ====================

    function testBurn() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        erc721.burn(1);

        assertEq(erc721.balanceOf(user1), 0);
        assertEq(erc721.totalSupply(), 0);
    }

    function testBurnEmitsTransferEvent() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        vm.expectEmit(true, true, true, true);
        emit IERC721.Transfer(user1, address(0), 1);
        erc721.burn(1);
    }

    function testBurnClearsApproval() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        erc721.approve(user2, 1);

        vm.prank(user1);
        erc721.burn(1);

        vm.expectRevert("ERC721: owner query for nonexistent token");
        erc721.ownerOf(1);
    }

    function testBurnClearsTokenURI() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        erc721.burn(1);

        vm.expectRevert("LibSVG: nonexistent token");
        erc721.tokenURI(1);
    }

    function testBurnRevertsForNonexistentToken() public {
        vm.expectRevert("ERC721: operator query for nonexistent token");
        erc721.burn(999);
    }

    function testBurnByApprovedAddress() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        erc721.approve(user2, 1);

        vm.prank(user2);
        erc721.burn(1);

        assertEq(erc721.totalSupply(), 0);
    }

    function testBurnByOperator() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        erc721.setApprovalForAll(operator, true);

        vm.prank(operator);
        erc721.burn(1);

        assertEq(erc721.totalSupply(), 0);
    }

    function testBurnRevertsForUnauthorizedCaller() public {
        erc721.mintTo(user1, 1);

        vm.prank(user2);
        vm.expectRevert("ERC721: caller is not owner nor approved");
        erc721.burn(1);
    }

    // ==================== Approval Tests ====================

    function testApprove() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        erc721.approve(user2, 1);

        assertEq(erc721.getApproved(1), user2);
    }

    function testApproveEmitsEvent() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        vm.expectEmit(true, true, true, true);
        emit IERC721.Approval(user1, user2, 1);
        erc721.approve(user2, 1);
    }

    function testApproveRevertsForNonexistentToken() public {
        vm.expectRevert("ERC721: approval for nonexistent token");
        erc721.approve(user2, 999);
    }

    function testApproveRevertsForCurrentOwner() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        vm.expectRevert("ERC721: approval to current owner");
        erc721.approve(user1, 1);
    }

    function testApproveRevertsForUnauthorizedCaller() public {
        erc721.mintTo(user1, 1);

        vm.prank(user2);
        vm.expectRevert("ERC721: approve caller is not owner nor approved for all");
        erc721.approve(operator, 1);
    }

    function testApproveByOperator() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        erc721.setApprovalForAll(operator, true);

        vm.prank(operator);
        erc721.approve(user2, 1);

        assertEq(erc721.getApproved(1), user2);
    }
}
