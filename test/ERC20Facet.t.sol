// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../contracts/interfaces/IDiamondCut.sol";
import "../contracts/facets/DiamondCutFacet.sol";
import "../contracts/facets/DiamondLoupeFacet.sol";
import "../contracts/facets/OwnershipFacet.sol";
import "../contracts/facets/ERC20Facet.sol";
import "../contracts/upgradeInitializers/DiamondInit.sol";
import "../contracts/Diamond.sol";

import "./helpers/DiamondUpgradeHelper.sol";

contract ERC20FacetTest is DiamondUpgradeHelper {
    Diamond diamond;
    DiamondCutFacet dCutFacet;
    DiamondLoupeFacet dLoupe;
    OwnershipFacet ownerF;
    ERC20Facet erc20Facet;
    DiamondInit diamondInit;

    ERC20Facet erc20;

    address owner;
    address user1 = address(0x1);
    address user2 = address(0x2);

    function setUp() public {
        owner = address(this);

        dCutFacet = new DiamondCutFacet();
        diamond = new Diamond(owner, address(dCutFacet), "DiamondNFT", "DNFT", "DiamondToken", "DTK", 18, 10e18, 1e15, 1);
        dLoupe = new DiamondLoupeFacet();
        ownerF = new OwnershipFacet();
        erc20Facet = new ERC20Facet();
        diamondInit = new DiamondInit();

        address[] memory addAddrs = new address[](3);
        addAddrs[0] = address(dLoupe);
        addAddrs[1] = address(ownerF);
        addAddrs[2] = address(erc20Facet);

        string[] memory names = new string[](3);
        names[0] = "DiamondLoupeFacet";
        names[1] = "OwnershipFacet";
        names[2] = "ERC20Facet";

        IDiamondCut.FacetCut[] memory cuts = buildAddCutsByNames(addAddrs, names);
        executeDiamondCut(
            IDiamondCut(address(diamond)),
            cuts,
            address(diamondInit),
            abi.encodeWithSelector(DiamondInit.init.selector)
        );

        erc20 = ERC20Facet(address(diamond));
    }

    // ==================== Initialization ====================

    function testERC20Name() public {
        assertEq(erc20.erc20Name(), "DiamondToken");
    }

    function testERC20Symbol() public {
        assertEq(erc20.erc20Symbol(), "DTK");
    }

    function testERC20Decimals() public {
        assertEq(erc20.erc20Decimals(), 18);
    }

    function testInitialTotalSupply() public {
        assertEq(erc20.erc20TotalSupply(), 0);
    }

    // ==================== Faucet Mint ====================

    function testFaucetMint() public {
        vm.prank(user1);
        erc20.faucetMint();

        assertEq(erc20.erc20BalanceOf(user1), 100e18);
        assertEq(erc20.erc20TotalSupply(), 100e18);
    }

    function testFaucetMintCooldown() public {
        vm.prank(user1);
        erc20.faucetMint();

        vm.prank(user1);
        vm.expectRevert("ERC20: faucet cooldown not elapsed");
        erc20.faucetMint();
    }

    function testFaucetMintAfterCooldown() public {
        vm.prank(user1);
        erc20.faucetMint();

        vm.warp(block.timestamp + 24 hours);

        vm.prank(user1);
        erc20.faucetMint();

        assertEq(erc20.erc20BalanceOf(user1), 200e18);
    }

    function testMultipleUsersFaucet() public {
        vm.prank(user1);
        erc20.faucetMint();

        vm.prank(user2);
        erc20.faucetMint();

        assertEq(erc20.erc20BalanceOf(user1), 100e18);
        assertEq(erc20.erc20BalanceOf(user2), 100e18);
        assertEq(erc20.erc20TotalSupply(), 200e18);
    }

    // ==================== Owner Mint ====================

    function testOwnerMint() public {
        erc20.mint(user1, 500e18);
        assertEq(erc20.erc20BalanceOf(user1), 500e18);
    }

    function testOwnerMintRevertsForNonOwner() public {
        vm.prank(user1);
        vm.expectRevert(LibDiamond.NotDiamondOwner.selector);
        erc20.mint(user1, 500e18);
    }

    // ==================== Transfer ====================

    function testTransfer() public {
        erc20.mint(user1, 100e18);

        vm.prank(user1);
        erc20.erc20Transfer(user2, 40e18);

        assertEq(erc20.erc20BalanceOf(user1), 60e18);
        assertEq(erc20.erc20BalanceOf(user2), 40e18);
    }

    function testTransferRevertsInsufficientBalance() public {
        vm.prank(user1);
        vm.expectRevert();
        erc20.erc20Transfer(user2, 1e18);
    }

    // ==================== Approve & TransferFrom ====================

    function testApproveAndTransferFrom() public {
        erc20.mint(user1, 100e18);

        vm.prank(user1);
        erc20.erc20Approve(user2, 50e18);
        assertEq(erc20.erc20Allowance(user1, user2), 50e18);

        vm.prank(user2);
        erc20.erc20TransferFrom(user1, user2, 30e18);

        assertEq(erc20.erc20BalanceOf(user1), 70e18);
        assertEq(erc20.erc20BalanceOf(user2), 30e18);
        assertEq(erc20.erc20Allowance(user1, user2), 20e18);
    }

    function testTransferFromRevertsInsufficientAllowance() public {
        erc20.mint(user1, 100e18);

        vm.prank(user1);
        erc20.erc20Approve(user2, 10e18);

        vm.prank(user2);
        vm.expectRevert("ERC20: insufficient allowance");
        erc20.erc20TransferFrom(user1, user2, 50e18);
    }

    function testInfiniteApproval() public {
        erc20.mint(user1, 100e18);

        vm.prank(user1);
        erc20.erc20Approve(user2, type(uint256).max);

        vm.prank(user2);
        erc20.erc20TransferFrom(user1, user2, 50e18);

        // Allowance should remain max
        assertEq(erc20.erc20Allowance(user1, user2), type(uint256).max);
    }
}
