// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;

import {LibAppStorage} from "../libraries/LibAppStorage.sol";
import {LibERC20} from "../libraries/LibERC20.sol";

contract ERC721BorrowerFacet {

    event ListedForBorrow(uint256 indexed tokenId, address indexed lender, uint256 collateral, uint256 duration);
    event BorrowListingCancelled(uint256 indexed tokenId, address indexed lender);
    event Borrowed(uint256 indexed tokenId, address indexed lender, address indexed borrower, uint256 collateral, uint256 expiry);
    event Returned(uint256 indexed tokenId, address indexed borrower, address indexed lender);
    event Liquidated(uint256 indexed tokenId, address indexed lender, address indexed borrower, uint256 collateral);

    function listForBorrow(uint256 tokenId, uint256 collateralRequired, uint256 duration) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.owners[tokenId] == msg.sender, "Borrow: not token owner");
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Idle, "Borrow: token not idle");
        require(collateralRequired > 0, "Borrow: collateral must be > 0");
        require(duration > 0, "Borrow: duration must be > 0");

        s.borrowTerms[tokenId] = LibAppStorage.BorrowTerms({
            collateralRequired: collateralRequired,
            duration: duration
        });

        emit ListedForBorrow(tokenId, msg.sender, collateralRequired, duration);
    }

    function cancelBorrowListing(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        require(s.owners[tokenId] == msg.sender, "Borrow: not token owner");
        require(s.borrowTerms[tokenId].collateralRequired > 0, "Borrow: no listing");
        require(s.tokenStatus[tokenId] != LibAppStorage.TokenStatus.Borrowed, "Borrow: already borrowed");

        delete s.borrowTerms[tokenId];

        emit BorrowListingCancelled(tokenId, msg.sender);
    }

    function borrow(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        LibAppStorage.BorrowTerms memory terms = s.borrowTerms[tokenId];
        require(terms.collateralRequired > 0, "Borrow: not listed for borrowing");
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Idle, "Borrow: token not idle");

        address lender = s.owners[tokenId];
        require(msg.sender != lender, "Borrow: cannot borrow own token");

        // Take ERC20 collateral from borrower (held by diamond)
        LibERC20._transferERC20(msg.sender, address(this), terms.collateralRequired);

        // Transfer NFT to borrower
        s.owners[tokenId] = msg.sender;
        s.balances[lender] -= 1;
        s.balances[msg.sender] += 1;
        delete s.tokenApprovals[tokenId];

        // Set borrowed state
        s.tokenStatus[tokenId] = LibAppStorage.TokenStatus.Borrowed;
        s.borrows[tokenId] = LibAppStorage.BorrowRecord({
            lender: lender,
            borrower: msg.sender,
            collateral: terms.collateralRequired,
            expiry: block.timestamp + terms.duration
        });

        emit Borrowed(tokenId, lender, msg.sender, terms.collateralRequired, block.timestamp + terms.duration);
    }

    function returnNFT(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        LibAppStorage.BorrowRecord memory record = s.borrows[tokenId];
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Borrowed, "Borrow: not borrowed");
        require(record.borrower == msg.sender, "Borrow: not borrower");

        // Transfer NFT back to lender
        s.owners[tokenId] = record.lender;
        s.balances[msg.sender] -= 1;
        s.balances[record.lender] += 1;
        delete s.tokenApprovals[tokenId];

        // Refund collateral to borrower
        LibERC20._transferERC20(address(this), msg.sender, record.collateral);

        // Clear borrow state
        s.tokenStatus[tokenId] = LibAppStorage.TokenStatus.Idle;
        delete s.borrows[tokenId];
        delete s.borrowTerms[tokenId];

        emit Returned(tokenId, msg.sender, record.lender);
    }

    function liquidate(uint256 tokenId) external {
        LibAppStorage.AppStorage storage s = LibAppStorage.appStorage();
        LibAppStorage.BorrowRecord memory record = s.borrows[tokenId];
        require(s.tokenStatus[tokenId] == LibAppStorage.TokenStatus.Borrowed, "Borrow: not borrowed");
        require(block.timestamp >= record.expiry, "Borrow: not expired");

        // Lender gets collateral, borrower keeps NFT
        LibERC20._transferERC20(address(this), record.lender, record.collateral);

        // Clear borrow state — NFT stays with borrower
        s.tokenStatus[tokenId] = LibAppStorage.TokenStatus.Idle;
        delete s.borrows[tokenId];
        delete s.borrowTerms[tokenId];

        emit Liquidated(tokenId, record.lender, record.borrower, record.collateral);
    }

    function getBorrowTerms(uint256 tokenId) external view returns (uint256 collateralRequired, uint256 duration) {
        LibAppStorage.BorrowTerms storage terms = LibAppStorage.appStorage().borrowTerms[tokenId];
        return (terms.collateralRequired, terms.duration);
    }

    function getBorrowRecord(uint256 tokenId) external view returns (address lender, address borrower, uint256 collateral, uint256 expiry) {
        LibAppStorage.BorrowRecord storage record = LibAppStorage.appStorage().borrows[tokenId];
        return (record.lender, record.borrower, record.collateral, record.expiry);
    }
}
