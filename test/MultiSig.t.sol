// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.0;

import "forge-std/Test.sol";
import "../contracts/interfaces/IDiamondCut.sol";
import "../contracts/facets/DiamondCutFacet.sol";
import "../contracts/facets/DiamondLoupeFacet.sol";
import "../contracts/facets/OwnershipFacet.sol";
import "../contracts/facets/ERC20Facet.sol";
import {MultiSig} from "../contracts/facets/MultiSigFacet.sol";
import "../contracts/upgradeInitializers/DiamondInit.sol";
import "../contracts/Diamond.sol";

import "./helpers/DiamondUpgradeHelper.sol";

contract MultiSigTest is DiamondUpgradeHelper {
    Diamond diamond;
    DiamondCutFacet dCutFacet;
    DiamondInit diamondInit;
    MultiSig multisig;

    OwnershipFacet ownership;
    ERC20Facet erc20;

    address signer1;
    address signer2;
    address signer3;
    address nonSigner = address(0x99);

    function setUp() public {
        signer1 = address(0x1);
        signer2 = address(0x2);
        signer3 = address(0x3);

        // Deploy diamond
        dCutFacet = new DiamondCutFacet();
        diamond = new Diamond(address(this), address(dCutFacet), "DiamondNFT", "DNFT", "DiamondToken", "DTK", 18, 10e18, 1e15, 1);
        diamondInit = new DiamondInit();

        address[] memory addAddrs = new address[](3);
        addAddrs[0] = address(new DiamondLoupeFacet());
        addAddrs[1] = address(new OwnershipFacet());
        addAddrs[2] = address(new ERC20Facet());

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

        ownership = OwnershipFacet(address(diamond));
        erc20 = ERC20Facet(address(diamond));

        // Deploy multisig with 2-of-3
        address[] memory signers = new address[](3);
        signers[0] = signer1;
        signers[1] = signer2;
        signers[2] = signer3;
        multisig = new MultiSig(signers, 2);

        // Transfer diamond ownership to multisig
        ownership.transferOwnership(address(multisig));
    }

    // ==================== Construction ====================

    function testMultisigSigners() public {
        address[] memory signers = multisig.getSigners();
        assertEq(signers.length, 3);
        assertEq(signers[0], signer1);
        assertEq(signers[1], signer2);
        assertEq(signers[2], signer3);
    }

    function testMultisigThreshold() public {
        assertEq(multisig.threshold(), 2);
    }

    function testDiamondOwnedByMultisig() public {
        assertEq(ownership.owner(), address(multisig));
    }

    // ==================== Submit & Confirm ====================

    function testSubmitTransaction() public {
        bytes memory data = abi.encodeWithSelector(ERC20Facet.mint.selector, nonSigner, 100e18);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(diamond), data);

        assertEq(txId, 0);
        assertEq(multisig.getTransactionCount(), 1);
    }

    function testSubmitRevertsNonSigner() public {
        bytes memory data = abi.encodeWithSelector(ERC20Facet.mint.selector, nonSigner, 100e18);

        vm.prank(nonSigner);
        vm.expectRevert("MultiSig: not a signer");
        multisig.submitTransaction(address(diamond), data);
    }

    function testConfirmTransaction() public {
        bytes memory data = abi.encodeWithSelector(ERC20Facet.mint.selector, nonSigner, 100e18);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(diamond), data);

        vm.prank(signer1);
        multisig.confirmTransaction(txId);

        (, , , uint256 confirmations) = multisig.getTransaction(txId);
        assertEq(confirmations, 1);
    }

    function testDoubleConfirmReverts() public {
        bytes memory data = abi.encodeWithSelector(ERC20Facet.mint.selector, nonSigner, 100e18);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(diamond), data);

        vm.prank(signer1);
        multisig.confirmTransaction(txId);

        vm.prank(signer1);
        vm.expectRevert("MultiSig: already confirmed");
        multisig.confirmTransaction(txId);
    }

    // ==================== Execute ====================

    function testExecuteTransaction() public {
        // Submit a mint tx targeting the diamond
        bytes memory data = abi.encodeWithSelector(ERC20Facet.mint.selector, nonSigner, 100e18);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(diamond), data);

        // Two signers confirm
        vm.prank(signer1);
        multisig.confirmTransaction(txId);

        vm.prank(signer2);
        multisig.confirmTransaction(txId);

        // Execute
        vm.prank(signer1);
        multisig.executeTransaction(txId);

        // Verify mint happened
        assertEq(erc20.erc20BalanceOf(nonSigner), 100e18);
    }

    function testExecuteRevertsNotEnoughConfirmations() public {
        bytes memory data = abi.encodeWithSelector(ERC20Facet.mint.selector, nonSigner, 100e18);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(diamond), data);

        vm.prank(signer1);
        multisig.confirmTransaction(txId);

        // Only 1 confirmation, need 2
        vm.prank(signer1);
        vm.expectRevert("MultiSig: not enough confirmations");
        multisig.executeTransaction(txId);
    }

    function testExecuteRevertsAlreadyExecuted() public {
        bytes memory data = abi.encodeWithSelector(ERC20Facet.mint.selector, nonSigner, 100e18);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(diamond), data);

        vm.prank(signer1);
        multisig.confirmTransaction(txId);
        vm.prank(signer2);
        multisig.confirmTransaction(txId);

        vm.prank(signer1);
        multisig.executeTransaction(txId);

        vm.prank(signer1);
        vm.expectRevert("MultiSig: tx already executed");
        multisig.executeTransaction(txId);
    }

    // ==================== Revoke ====================

    function testRevokeConfirmation() public {
        bytes memory data = abi.encodeWithSelector(ERC20Facet.mint.selector, nonSigner, 100e18);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(diamond), data);

        vm.prank(signer1);
        multisig.confirmTransaction(txId);

        vm.prank(signer1);
        multisig.revokeConfirmation(txId);

        (, , , uint256 confirmations) = multisig.getTransaction(txId);
        assertEq(confirmations, 0);
    }

    // ==================== Self-Governance ====================

    function testAddSignerViaSelfTransaction() public {
        address newSigner = address(0x4);
        bytes memory data = abi.encodeWithSelector(MultiSig.addSigner.selector, newSigner);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(multisig), data);

        vm.prank(signer1);
        multisig.confirmTransaction(txId);
        vm.prank(signer2);
        multisig.confirmTransaction(txId);

        vm.prank(signer1);
        multisig.executeTransaction(txId);

        assertTrue(multisig.isSigner(newSigner));
        assertEq(multisig.getSigners().length, 4);
    }

    function testChangeThresholdViaSelfTransaction() public {
        bytes memory data = abi.encodeWithSelector(MultiSig.changeThreshold.selector, 3);

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(multisig), data);

        vm.prank(signer1);
        multisig.confirmTransaction(txId);
        vm.prank(signer2);
        multisig.confirmTransaction(txId);

        vm.prank(signer1);
        multisig.executeTransaction(txId);

        assertEq(multisig.threshold(), 3);
    }

    function testAddSignerDirectCallReverts() public {
        vm.prank(signer1);
        vm.expectRevert("MultiSig: must be called via multisig transaction");
        multisig.addSigner(address(0x4));
    }

    // ==================== DiamondCut via Multisig ====================

    function testDiamondCutViaMultisig() public {
        // Deploy a new ERC20Facet (simulating an upgrade)
        ERC20Facet newErc20 = new ERC20Facet();

        // Build replace cuts
        IDiamondCut.FacetCut[] memory cuts = new IDiamondCut.FacetCut[](1);
        bytes4[] memory selectors = new bytes4[](1);
        selectors[0] = ERC20Facet.faucetMint.selector;
        cuts[0] = IDiamondCut.FacetCut({
            facetAddress: address(newErc20),
            action: IDiamondCut.FacetCutAction.Replace,
            functionSelectors: selectors
        });

        bytes memory data = abi.encodeWithSelector(
            IDiamondCut.diamondCut.selector,
            cuts,
            address(0),
            ""
        );

        vm.prank(signer1);
        uint256 txId = multisig.submitTransaction(address(diamond), data);

        vm.prank(signer1);
        multisig.confirmTransaction(txId);
        vm.prank(signer2);
        multisig.confirmTransaction(txId);

        vm.prank(signer3);
        multisig.executeTransaction(txId);

        // Verify the facet was replaced — faucetMint should still work
        vm.prank(address(0x5));
        erc20.faucetMint();
        assertEq(erc20.erc20BalanceOf(address(0x5)), 100e18);
    }
}
