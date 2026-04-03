// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "../libraries/LibAppStorage.sol";
import {LibDiamond} from "../libraries/LibDiamond.sol";
import {LibERC20} from "../libraries/LibERC20.sol";

contract StakingFacet {

    event Staked(address indexed staker, uint256 indexed tokenId);
    event Unstaked(address indexed staker, uint256 indexed tokenId, uint256 reward);
    event RewardsClaimed(address indexed staker, uint256 indexed tokenId, uint256 reward);
    event RewardRateUpdated(uint256 newRate);

    function stake(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.owners[tokenId] == msg.sender, "Staking: not token owner");
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Idle, "Staking: token not idle");

        // Transfer NFT to diamond (custody)
        s.owners[tokenId] = address(this);
        s.balances[msg.sender] -= 1;
        s.balances[address(this)] += 1;
        delete s.tokenApprovals[tokenId];

        // Record staking info
        s.tokenStatus[tokenId] = LibAppStorage.TokenStatus.Staked;
        s.staker[tokenId] = msg.sender;
        s.stakeTimestamp[tokenId] = block.timestamp;

        emit Staked(msg.sender, tokenId);
    }

    function unstake(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.staker[tokenId] == msg.sender, "Staking: not staker");
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Staked, "Staking: not staked");

        // Calculate and mint rewards
        uint256 reward = _pendingRewards(s, tokenId);
        if (reward > 0) {
            LibERC20._mintERC20(msg.sender, reward);
        }

        // Accumulate total stake time
        s.totalStakeTime[tokenId] += block.timestamp - s.stakeTimestamp[tokenId];

        // Transfer NFT back to staker
        s.owners[tokenId] = msg.sender;
        s.balances[address(this)] -= 1;
        s.balances[msg.sender] += 1;

        // Clear staking state
        s.tokenStatus[tokenId] = LibAppStorage.TokenStatus.Idle;
        delete s.staker[tokenId];
        delete s.stakeTimestamp[tokenId];

        emit Unstaked(msg.sender, tokenId, reward);
    }

    function claimRewards(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.staker[tokenId] == msg.sender, "Staking: not staker");
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Staked, "Staking: not staked");

        uint256 reward = _pendingRewards(s, tokenId);
        require(reward > 0, "Staking: no rewards");

        // Accumulate stake time and reset timestamp
        s.totalStakeTime[tokenId] += block.timestamp - s.stakeTimestamp[tokenId];
        s.stakeTimestamp[tokenId] = block.timestamp;

        LibERC20._mintERC20(msg.sender, reward);

        emit RewardsClaimed(msg.sender, tokenId, reward);
    }

    function pendingRewards(uint256 tokenId) external view returns (uint256) {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        return _pendingRewards(s, tokenId);
    }

    function setRewardRate(uint256 rate) external {
        LibDiamond.enforceIsContractOwner();
        LibAppStorage.appStorage().rewardRatePerSecond = rate;
        emit RewardRateUpdated(rate);
    }

    function getRewardRate() external view returns (uint256) {
        return LibAppStorage.appStorage().rewardRatePerSecond;
    }

    function getStaker(uint256 tokenId) external view returns (address) {
        return LibAppStorage.appStorage().staker[tokenId];
    }

    function _pendingRewards(LibAppStorage.AppStorage storage s, uint256 tokenId) internal view returns (uint256) {
        if (s.tokenStatus[tokenId] != LibAppStorage.TokenStatus.Staked) return 0;
        return (block.timestamp - s.stakeTimestamp[tokenId]) * s.rewardRatePerSecond;
    }
}
