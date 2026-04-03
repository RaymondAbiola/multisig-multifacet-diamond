// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../contracts/interfaces/IDiamondCut.sol";
import "../contracts/facets/DiamondCutFacet.sol";
import "../contracts/facets/DiamondLoupeFacet.sol";
import "../contracts/facets/OwnershipFacet.sol";
import "../contracts/facets/ERC721Facet.sol";
import "../contracts/facets/ERC20Facet.sol";
import "../contracts/facets/StakingFacet.sol";
import "../contracts/upgradeInitializers/DiamondInit.sol";
import "../contracts/Diamond.sol";

import "./helpers/DiamondUpgradeHelper.sol";

contract StakingFacetTest is DiamondUpgradeHelper {
    Diamond diamond;
    DiamondCutFacet dCutFacet;
    DiamondInit diamondInit;

    ERC721Facet erc721;
    ERC20Facet erc20;
    StakingFacet staking;

    address owner;
    address user1 = address(0x1);
    address user2 = address(0x2);

    function setUp() public {
        owner = address(this);

        dCutFacet = new DiamondCutFacet();
        // rewardRate = 1e15 per second (0.001 token/sec)
        diamond = new Diamond(owner, address(dCutFacet), "DiamondNFT", "DNFT", "DiamondToken", "DTK", 18, 10e18, 1e15, 1);
        diamondInit = new DiamondInit();

        address[] memory addAddrs = new address[](6);
        addAddrs[0] = address(new DiamondLoupeFacet());
        addAddrs[1] = address(new OwnershipFacet());
        addAddrs[2] = address(new ERC721Facet());
        addAddrs[3] = address(new ERC20Facet());
        addAddrs[4] = address(new StakingFacet());
        // We need SVGFacet for tokenURI but not for staking tests — skip it
        // ERC721Facet mint functions don't need SVGFacet

        string[] memory names = new string[](5);
        names[0] = "DiamondLoupeFacet";
        names[1] = "OwnershipFacet";
        names[2] = "ERC721Facet";
        names[3] = "ERC20Facet";
        names[4] = "StakingFacet";

        // Resize addAddrs to match
        address[] memory trimmed = new address[](5);
        for (uint256 i = 0; i < 5; i++) trimmed[i] = addAddrs[i];

        IDiamondCut.FacetCut[] memory cuts = buildAddCutsByNames(trimmed, names);
        executeDiamondCut(
            IDiamondCut(address(diamond)),
            cuts,
            address(diamondInit),
            abi.encodeWithSelector(DiamondInit.init.selector)
        );

        erc721 = ERC721Facet(address(diamond));
        erc20 = ERC20Facet(address(diamond));
        staking = StakingFacet(address(diamond));
    }

    // ==================== Stake ====================

    function testStake() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        staking.stake(1);

        assertEq(erc721.ownerOf(1), address(diamond));
        assertEq(staking.getStaker(1), user1);
    }

    function testStakeRevertsNotOwner() public {
        erc721.mintTo(user1, 1);

        vm.prank(user2);
        vm.expectRevert("Staking: not token owner");
        staking.stake(1);
    }

    function testStakeRevertsAlreadyStaked() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        staking.stake(1);

        vm.prank(user1);
        vm.expectRevert("Staking: not token owner");
        staking.stake(1);
    }

    // ==================== Unstake ====================

    function testUnstake() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        staking.stake(1);

        vm.warp(block.timestamp + 1000);

        vm.prank(user1);
        staking.unstake(1);

        assertEq(erc721.ownerOf(1), user1);
        // 1000 seconds * 1e15 = 1e18 = 1 token
        assertEq(erc20.erc20BalanceOf(user1), 1e18);
    }

    function testUnstakeRevertsNotStaker() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        staking.stake(1);

        vm.prank(user2);
        vm.expectRevert("Staking: not staker");
        staking.unstake(1);
    }

    // ==================== Claim Rewards ====================

    function testClaimRewards() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        staking.stake(1);

        vm.warp(block.timestamp + 500);

        vm.prank(user1);
        staking.claimRewards(1);

        // 500 seconds * 1e15 = 5e17
        assertEq(erc20.erc20BalanceOf(user1), 5e17);
        // Token should still be staked
        assertEq(erc721.ownerOf(1), address(diamond));
    }

    // ==================== Pending Rewards ====================

    function testPendingRewards() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        staking.stake(1);

        vm.warp(block.timestamp + 2000);

        uint256 pending = staking.pendingRewards(1);
        assertEq(pending, 2000 * 1e15);
    }

    // ==================== Set Reward Rate ====================

    function testSetRewardRate() public {
        staking.setRewardRate(2e15);
        assertEq(staking.getRewardRate(), 2e15);
    }

    function testSetRewardRateRevertsNonOwner() public {
        vm.prank(user1);
        vm.expectRevert(LibDiamond.NotDiamondOwner.selector);
        staking.setRewardRate(2e15);
    }

    // ==================== Token Status Guard ====================

    function testCannotTransferStakedToken() public {
        erc721.mintTo(user1, 1);

        vm.prank(user1);
        staking.stake(1);

        // Diamond holds the token, but even if we try to transfer, status guard should block
        vm.prank(user1);
        vm.expectRevert("ERC721: caller is not owner nor approved");
        erc721.transferFrom(user1, user2, 1);
    }
}
