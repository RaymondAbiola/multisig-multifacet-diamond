// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "./LibAppStorage.sol";

library LibSVG {

    // ── Color palettes ──
    // Background colors (10 options)
    function _bgColor(uint8 idx) private pure returns (string memory) {
        string[10] memory colors = ["#1a1a2e", "#16213e", "#0f3460", "#533483", "#2c3e50", "#1b2631", "#0e4d45", "#4a0e2e", "#2d1b69", "#1c3a13"];
        return colors[idx % 10];
    }

    // Body colors (10 options)
    function _bodyColor(uint8 idx) private pure returns (string memory) {
        string[10] memory colors = ["#e94560", "#00adb5", "#f08a5d", "#b83b5e", "#6a2c70", "#48c9b0", "#f39c12", "#8e44ad", "#2ecc71", "#e74c3c"];
        return colors[idx % 10];
    }

    // Accessory colors (10 options)
    function _accColor(uint8 idx) private pure returns (string memory) {
        string[10] memory colors = ["#ffd700", "#c0c0c0", "#ff6b6b", "#4ecdc4", "#45b7d1", "#96ceb4", "#ffeaa7", "#dda0dd", "#98d8c8", "#f7dc6f"];
        return colors[idx % 10];
    }

    // Pattern colors (10 options)
    function _patternColor(uint8 idx) private pure returns (string memory) {
        string[10] memory colors = ["#ffffff", "#e0e0e0", "#ffeb3b", "#76ff03", "#00e5ff", "#ff4081", "#7c4dff", "#ff6e40", "#64ffda", "#eeff41"];
        return colors[idx % 10];
    }

    // Color scheme accent (10 options)
    function _accentColor(uint8 idx) private pure returns (string memory) {
        string[10] memory colors = ["#ff2e63", "#08d9d6", "#f9ed69", "#f38181", "#aa96da", "#a8e6cf", "#fdcb6e", "#6c5ce7", "#00b894", "#fd79a8"];
        return colors[idx % 10];
    }

    function buildTokenURI(uint256 tokenId) internal view returns (string memory) {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.owners[tokenId] != address(0), "LibSVG: nonexistent token");

        LibAppStorage.NFTTraits storage traits = s.nftTraits[tokenId];
        LibAppStorage.TokenStatus status = s.tokenStatus[tokenId];

        string memory svg = _buildSVG(tokenId, traits, status, s);
        string memory attributes = _buildAttributes(tokenId, traits, status, s);

        return string(abi.encodePacked(
            "data:application/json;base64,",
            _base64Encode(bytes(string(abi.encodePacked(
                '{"name":"Diamond NFT #', _toString(tokenId),
                '","description":"A dynamic on-chain NFT from the MultiSig Diamond"',
                ',"image":"data:image/svg+xml;base64,', _base64Encode(bytes(svg)),
                '","attributes":', attributes, '}'
            ))))
        ));
    }

    function buildRawSVG(uint256 tokenId) internal view returns (string memory) {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.owners[tokenId] != address(0), "LibSVG: nonexistent token");
        LibAppStorage.NFTTraits storage traits = s.nftTraits[tokenId];
        LibAppStorage.TokenStatus status = s.tokenStatus[tokenId];
        return _buildSVG(tokenId, traits, status, s);
    }

    function _buildSVG(
        uint256 tokenId,
        LibAppStorage.NFTTraits storage traits,
        LibAppStorage.TokenStatus status,
        LibAppStorage.AppStorage storage s
    ) private view returns (string memory) {
        string memory bgCol = _bgColor(traits.background);
        string memory bodyCol = _bodyColor(traits.body);
        string memory accCol = _accColor(traits.accessory);
        string memory patCol = _patternColor(traits.pattern);
        string memory accentCol = _accentColor(traits.colorScheme);

        // Base SVG
        string memory svg = string(abi.encodePacked(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 400">',
            // Background
            '<rect width="400" height="400" fill="', bgCol, '"/>',
            // Body - diamond shape
            '<polygon points="200,60 320,200 200,340 80,200" fill="', bodyCol, '" stroke="', accentCol, '" stroke-width="3"/>',
            // Inner pattern
            '<polygon points="200,100 280,200 200,300 120,200" fill="none" stroke="', patCol, '" stroke-width="2" stroke-dasharray="', _patternDash(traits.pattern), '"/>'
        ));

        svg = string(abi.encodePacked(
            svg,
            // Accessory - top gem
            '<circle cx="200" cy="80" r="15" fill="', accCol, '"/>',
            // Side gems
            '<circle cx="100" cy="200" r="8" fill="', accCol, '" opacity="0.7"/>',
            '<circle cx="300" cy="200" r="8" fill="', accCol, '" opacity="0.7"/>',
            // Token ID
            '<text x="200" y="210" text-anchor="middle" font-size="24" fill="white" font-family="monospace">#', _toString(tokenId), '</text>'
        ));

        // Trade count visual (border glow intensity)
        uint256 trades = s.tradeCount[tokenId];
        if (trades > 0) {
            uint256 glowOpacity = trades > 10 ? 80 : trades * 8;
            svg = string(abi.encodePacked(
                svg,
                '<polygon points="200,55 325,200 200,345 75,200" fill="none" stroke="', accentCol, '" stroke-width="2" opacity="0.', _toString(glowOpacity), '"/>'
            ));
        }

        // Stake time visual (bottom bar)
        uint256 stakeTime = s.totalStakeTime[tokenId];
        if (stakeTime > 0) {
            uint256 barWidth = stakeTime / 3600; // 1px per hour staked
            if (barWidth > 360) barWidth = 360;
            svg = string(abi.encodePacked(
                svg,
                '<rect x="20" y="370" width="', _toString(barWidth), '" height="6" rx="3" fill="', accentCol, '" opacity="0.6"/>'
            ));
        }

        // Status overlay
        svg = string(abi.encodePacked(svg, _statusOverlay(tokenId, status, s)));

        svg = string(abi.encodePacked(svg, '</svg>'));
        return svg;
    }

    function _statusOverlay(
        uint256 tokenId,
        LibAppStorage.TokenStatus status,
        LibAppStorage.AppStorage storage s
    ) private view returns (string memory) {
        if (status == LibAppStorage.TokenStatus.Staked) {
            uint256 pending = (block.timestamp - s.stakeTimestamp[tokenId]) * s.rewardRatePerSecond;
            uint256 whole = pending / 1e18;
            return string(abi.encodePacked(
                '<rect x="0" y="0" width="400" height="40" fill="#f39c12" opacity="0.9"/>',
                '<text x="200" y="28" text-anchor="middle" font-size="16" fill="white" font-family="monospace">STAKED | Rewards: ', _toString(whole), ' tokens</text>'
            ));
        } else if (status == LibAppStorage.TokenStatus.Listed) {
            uint256 price = s.listings[tokenId].price;
            uint256 whole = price / 1e18;
            return string(abi.encodePacked(
                '<rect x="0" y="0" width="400" height="40" fill="#2ecc71" opacity="0.9"/>',
                '<text x="200" y="28" text-anchor="middle" font-size="16" fill="white" font-family="monospace">FOR SALE | ', _toString(whole), ' tokens</text>'
            ));
        } else if (status == LibAppStorage.TokenStatus.Borrowed) {
            uint256 expiry = s.borrows[tokenId].expiry;
            string memory expiryText = block.timestamp >= expiry ? "EXPIRED" : "ACTIVE";
            return string(abi.encodePacked(
                '<rect x="0" y="0" width="400" height="40" fill="#e74c3c" opacity="0.9"/>',
                '<text x="200" y="28" text-anchor="middle" font-size="16" fill="white" font-family="monospace">BORROWED | ', expiryText, '</text>'
            ));
        }
        return "";
    }

    function _buildAttributes(
        uint256 tokenId,
        LibAppStorage.NFTTraits storage traits,
        LibAppStorage.TokenStatus status,
        LibAppStorage.AppStorage storage s
    ) private view returns (string memory) {
        string memory part1 = _traitAttributes(traits);
        string memory part2 = _stateAttributes(tokenId, status, s);
        return string(abi.encodePacked('[', part1, ',', part2, ']'));
    }

    function _traitAttributes(LibAppStorage.NFTTraits storage traits) private view returns (string memory) {
        return string(abi.encodePacked(
            '{"trait_type":"Background","value":"', _toString(uint256(traits.background)),
            '"},{"trait_type":"Body","value":"', _toString(uint256(traits.body)),
            '"},{"trait_type":"Accessory","value":"', _toString(uint256(traits.accessory)),
            '"},{"trait_type":"Pattern","value":"', _toString(uint256(traits.pattern)),
            '"},{"trait_type":"Color Scheme","value":"', _toString(uint256(traits.colorScheme)), '"}'
        ));
    }

    function _stateAttributes(
        uint256 tokenId,
        LibAppStorage.TokenStatus status,
        LibAppStorage.AppStorage storage s
    ) private view returns (string memory) {
        string memory statusStr;
        if (status == LibAppStorage.TokenStatus.Idle) statusStr = "Idle";
        else if (status == LibAppStorage.TokenStatus.Staked) statusStr = "Staked";
        else if (status == LibAppStorage.TokenStatus.Listed) statusStr = "Listed";
        else statusStr = "Borrowed";

        string memory tradeStr = _toString(s.tradeCount[tokenId]);
        string memory stakeStr = _toString(s.totalStakeTime[tokenId] / 3600);

        return string(abi.encodePacked(
            '{"trait_type":"Status","value":"', statusStr,
            '"},{"trait_type":"Trade Count","value":', tradeStr,
            '},{"trait_type":"Total Stake Time (hours)","value":', stakeStr, '}'
        ));
    }

    function _patternDash(uint8 idx) private pure returns (string memory) {
        string[10] memory patterns = ["5,5", "10,5", "15,10", "3,3", "20,5", "8,4", "12,8", "6,2", "4,8", "10,10"];
        return patterns[idx % 10];
    }

    // ── Utility functions ──

    function _toString(uint256 value) internal pure returns (string memory) {
        if (value == 0) return "0";
        uint256 temp = value;
        uint256 digits;
        while (temp != 0) {
            digits++;
            temp /= 10;
        }
        bytes memory buffer = new bytes(digits);
        while (value != 0) {
            digits -= 1;
            buffer[digits] = bytes1(uint8(48 + uint256(value % 10)));
            value /= 10;
        }
        return string(buffer);
    }

    // Base64 encoding
    bytes internal constant TABLE = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

    function _base64Encode(bytes memory data) internal pure returns (string memory) {
        if (data.length == 0) return "";

        uint256 len = 4 * ((data.length + 2) / 3);
        bytes memory result = new bytes(len);
        uint256 resultIndex = 0;
        uint256 dataIndex = 0;

        while (dataIndex < data.length) {
            uint256 a = uint256(uint8(data[dataIndex]));
            uint256 b = dataIndex + 1 < data.length ? uint256(uint8(data[dataIndex + 1])) : 0;
            uint256 c = dataIndex + 2 < data.length ? uint256(uint8(data[dataIndex + 2])) : 0;

            uint256 triple = (a << 16) | (b << 8) | c;

            result[resultIndex++] = TABLE[(triple >> 18) & 0x3F];
            result[resultIndex++] = TABLE[(triple >> 12) & 0x3F];
            result[resultIndex++] = dataIndex + 1 < data.length ? TABLE[(triple >> 6) & 0x3F] : bytes1("=");
            result[resultIndex++] = dataIndex + 2 < data.length ? TABLE[triple & 0x3F] : bytes1("=");

            dataIndex += 3;
        }

        return string(result);
    }
}
