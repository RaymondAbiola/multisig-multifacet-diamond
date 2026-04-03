// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

library LibAppStorage {

    enum TokenStatus { Idle, Staked, Listed, Borrowed }

    struct NFTTraits {
        uint8 background;
        uint8 body;
        uint8 accessory;
        uint8 pattern;
        uint8 colorScheme;
    }

    struct Listing {
        address seller;
        uint256 price;
    }

    struct BorrowTerms {
        uint256 collateralRequired;
        uint256 duration;
    }

    struct BorrowRecord {
        address lender;
        address borrower;
        uint256 collateral;
        uint256 expiry;
    }

    struct AppStorage {
        // ── ERC721 ──
        string name;
        string symbol;
        mapping(uint256 => address) owners;
        mapping(address => uint256) balances;
        mapping(uint256 => address) tokenApprovals;
        mapping(address => mapping(address => bool)) operatorApprovals;
        uint256 totalSupply;
        uint256[] allTokens;
        mapping(uint256 => uint256) allTokensIndex;
        uint256 nextTokenId;
        uint256 mintPrice;

        // ── ERC20 ──
        string erc20Name;
        string erc20Symbol;
        uint8 erc20Decimals;
        uint256 erc20TotalSupply;
        mapping(address => uint256) erc20Balances;
        mapping(address => mapping(address => uint256)) erc20Allowances;
        mapping(address => uint256) lastFaucetClaim;

        // ── Token Status (cross-cutting) ──
        mapping(uint256 => TokenStatus) tokenStatus;

        // ── NFT Traits & Metadata ──
        mapping(uint256 => NFTTraits) nftTraits;
        mapping(uint256 => uint256) tradeCount;
        mapping(uint256 => uint256) totalStakeTime;

        // ── Staking ──
        mapping(uint256 => address) staker;
        mapping(uint256 => uint256) stakeTimestamp;
        uint256 rewardRatePerSecond;

        // ── Marketplace ──
        mapping(uint256 => Listing) listings;

        // ── Borrowing ──
        mapping(uint256 => BorrowTerms) borrowTerms;
        mapping(uint256 => BorrowRecord) borrows;
    }

    function appStorage() internal pure returns (AppStorage storage s) {
        assembly {
            s.slot := 0
        }
    }
}
