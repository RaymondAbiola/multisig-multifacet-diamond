// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../contracts/interfaces/IDiamondCut.sol";
import "../contracts/facets/DiamondCutFacet.sol";
import "../contracts/facets/DiamondLoupeFacet.sol";
import "../contracts/facets/OwnershipFacet.sol";
import "../contracts/facets/ERC721Facet.sol";
import "../contracts/facets/ERC20Facet.sol";
import "../contracts/facets/ERC721BorrowerFacet.sol";
import "../contracts/upgradeInitializers/DiamondInit.sol";
import "../contracts/Diamond.sol";

import "./helpers/DiamondUpgradeHelper.sol";

contract ERC721BorrowerFacetTest is DiamondUpgradeHelper {
    Diamond diamond;
    DiamondCutFacet dCutFacet;
    DiamondInit diamondInit;

    ERC721Facet erc721;
    ERC20Facet erc20;
    ERC721BorrowerFacet borrower;

    address owner;
    address lender = address(0x1);
    address borrowerAddr = address(0x2);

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
        addAddrs[4] = address(new ERC721BorrowerFacet());

        string[] memory names = new string[](5);
        names[0] = "DiamondLoupeFacet";
        names[1] = "OwnershipFacet";
        names[2] = "ERC721Facet";
        names[3] = "ERC20Facet";
        names[4] = "ERC721BorrowerFacet";

        IDiamondCut.FacetCut[] memory cuts = buildAddCutsByNames(addAddrs, names);
        executeDiamondCut(
            IDiamondCut(address(diamond)),
            cuts,
            address(diamondInit),
            abi.encodeWithSelector(DiamondInit.init.selector)
        );

        erc721 = ERC721Facet(address(diamond));
        erc20 = ERC20Facet(address(diamond));
        borrower = ERC721BorrowerFacet(address(diamond));

        // Setup: lender has an NFT, borrower has ERC20 for collateral
        erc721.mintTo(lender, 1);
        erc20.mint(borrowerAddr, 500e18);
    }

    // ==================== List For Borrow ====================

    function testListForBorrow() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        (uint256 collateral, uint256 duration) = borrower.getBorrowTerms(1);
        assertEq(collateral, 100e18);
        assertEq(duration, 7 days);
    }

    function testListForBorrowRevertsNotOwner() public {
        vm.prank(borrowerAddr);
        vm.expectRevert("Borrow: not token owner");
        borrower.listForBorrow(1, 100e18, 7 days);
    }

    function testListForBorrowRevertsZeroCollateral() public {
        vm.prank(lender);
        vm.expectRevert("Borrow: collateral must be > 0");
        borrower.listForBorrow(1, 0, 7 days);
    }

    // ==================== Cancel Borrow Listing ====================

    function testCancelBorrowListing() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        vm.prank(lender);
        borrower.cancelBorrowListing(1);

        (uint256 collateral,) = borrower.getBorrowTerms(1);
        assertEq(collateral, 0);
    }

    // ==================== Borrow ====================

    function testBorrow() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        vm.prank(borrowerAddr);
        borrower.borrow(1);

        assertEq(erc721.ownerOf(1), borrowerAddr);
        assertEq(erc20.erc20BalanceOf(borrowerAddr), 400e18); // 500 - 100 collateral

        (address recLender, address recBorrower, uint256 collateral, uint256 expiry) = borrower.getBorrowRecord(1);
        assertEq(recLender, lender);
        assertEq(recBorrower, borrowerAddr);
        assertEq(collateral, 100e18);
        assertEq(expiry, block.timestamp + 7 days);
    }

    function testBorrowRevertsOwnToken() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        erc20.mint(lender, 200e18);
        vm.prank(lender);
        vm.expectRevert("Borrow: cannot borrow own token");
        borrower.borrow(1);
    }

    function testBorrowRevertsNotListed() public {
        vm.prank(borrowerAddr);
        vm.expectRevert("Borrow: not listed for borrowing");
        borrower.borrow(1);
    }

    // ==================== Cannot Transfer Borrowed Token ====================

    function testCannotTransferBorrowedToken() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        vm.prank(borrowerAddr);
        borrower.borrow(1);

        vm.prank(borrowerAddr);
        vm.expectRevert("ERC721: token not idle");
        erc721.transferFrom(borrowerAddr, address(0x3), 1);
    }

    // ==================== Return NFT ====================

    function testReturnNFT() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        vm.prank(borrowerAddr);
        borrower.borrow(1);

        vm.prank(borrowerAddr);
        borrower.returnNFT(1);

        assertEq(erc721.ownerOf(1), lender);
        assertEq(erc20.erc20BalanceOf(borrowerAddr), 500e18); // collateral refunded
    }

    function testReturnRevertsNotBorrower() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        vm.prank(borrowerAddr);
        borrower.borrow(1);

        vm.prank(lender);
        vm.expectRevert("Borrow: not borrower");
        borrower.returnNFT(1);
    }

    // ==================== Liquidate ====================

    function testLiquidate() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        vm.prank(borrowerAddr);
        borrower.borrow(1);

        // Warp past expiry
        vm.warp(block.timestamp + 8 days);

        // Anyone can liquidate
        borrower.liquidate(1);

        // Borrower keeps NFT
        assertEq(erc721.ownerOf(1), borrowerAddr);
        // Lender gets collateral
        assertEq(erc20.erc20BalanceOf(lender), 100e18);
    }

    function testLiquidateRevertsNotExpired() public {
        vm.prank(lender);
        borrower.listForBorrow(1, 100e18, 7 days);

        vm.prank(borrowerAddr);
        borrower.borrow(1);

        vm.expectRevert("Borrow: not expired");
        borrower.liquidate(1);
    }
}
