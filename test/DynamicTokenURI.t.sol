//SPDX-License-Identifier: Anti-996 License
pragma solidity ^0.8.10;

import {Test} from "forge-std/Test.sol";
import {ERC721Creator} from "manifoldxyz/creator-core/ERC721Creator.sol";
import {
    ICreatorExtensionTokenURI
} from "manifoldxyz/creator-core/extensions/ICreatorExtensionTokenURI.sol";
import {
    IERC721CreatorExtensionApproveTransfer
} from "manifoldxyz/creator-core/extensions/ERC721/IERC721CreatorExtensionApproveTransfer.sol";
import {IERC721Receiver} from "openzeppelin/token/ERC721/IERC721Receiver.sol";
import {ERC165Checker} from "openzeppelin/utils/introspection/ERC165Checker.sol";
import {Strings} from "openzeppelin/utils/Strings.sol";

import {DynamicTokenURI} from "../src/DynamicTokenURI.sol";

/// @dev Owns its extension and mints again whenever it is paid for a mint.
contract ReentrantOwner is IERC721Receiver {
    DynamicTokenURI public extension = new DynamicTokenURI();
    address private token;
    uint16 private batchCount;
    uint256 private reentriesLeft;

    function configure(address token_, uint256 maxSupply, uint256 mintCost, uint256 reentries)
        external
    {
        token = token_;
        reentriesLeft = reentries;
        extension.setExtensionConfig(token_, "ipfs://x/", maxSupply, mintCost);
    }

    /// @param count Tokens per batch, or 0 to use `mint`
    function start(uint16 count) external payable {
        batchCount = count;
        _mint(msg.value);
    }

    receive() external payable {
        if (reentriesLeft != 0) {
            --reentriesLeft;
            _mint(msg.value);
        }
    }

    function _mint(uint256 value) private {
        if (batchCount == 0) extension.mint{value: value}(token);
        else extension.mintBatch{value: value}(token, batchCount);
    }

    function onERC721Received(address, address, uint256, bytes calldata)
        external
        pure
        returns (bytes4)
    {
        return IERC721Receiver.onERC721Received.selector;
    }
}

/// @dev Owns its extension but cannot receive ETH.
contract NonPayableOwner {
    DynamicTokenURI public extension = new DynamicTokenURI();

    function configure(address token, uint256 mintCost) external {
        extension.setExtensionConfig(token, "ipfs://x/", 1, mintCost);
    }
}

/// @dev Mints again from the ERC721 receiver callback.
contract ReentrantMinter is IERC721Receiver {
    DynamicTokenURI private extension;
    address private token;

    constructor(DynamicTokenURI extension_, address token_) {
        extension = extension_;
        token = token_;
    }

    function start() external {
        extension.mint(token);
    }

    function onERC721Received(address, address, uint256, bytes calldata) external returns (bytes4) {
        extension.mint(token);
        return IERC721Receiver.onERC721Received.selector;
    }
}

contract DynamicTokenURITest is Test {
    // users
    address creator = address(0xC12EA7012);
    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    // contracts
    ERC721Creator private token;
    DynamicTokenURI private extension;

    // data
    string baseURI = "ipfs://ipfs/examplevhbgbfjdg/";
    uint256 maxSupply = 24;
    uint256 mintCost = 0.1 ether;

    function setUp() public {
        // Deploy the creator contract
        vm.prank(creator);
        token = new ERC721Creator("OONA", "OONA42069");

        // Deploy the extension contract
        vm.prank(creator);
        extension = new DynamicTokenURI();
        vm.prank(creator);
        extension.setExtensionConfig(address(token), baseURI, maxSupply, mintCost);

        // Register the extension in the creator contract
        vm.prank(creator);
        token.registerExtension(address(extension), "");

        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
    }

    function testSupportsInterface() public view {
        assert(
            ERC165Checker.supportsInterface(
                address(extension), type(ICreatorExtensionTokenURI).interfaceId
            )
        );
        assert(
            ERC165Checker.supportsInterface(
                address(extension), type(IERC721CreatorExtensionApproveTransfer).interfaceId
            )
        );
    }

    function testSimpleMintAndTransfer() public {
        uint256 balanceBefore = address(creator).balance;

        // 1. Alice mints a token
        vm.prank(alice);
        uint256 tokenId = extension.mint{value: mintCost}(address(token));
        string memory aliceURI = token.tokenURI(tokenId);
        string memory expectedAliceURI = string(abi.encodePacked(baseURI, "1.json"));
        assertEq(aliceURI, expectedAliceURI);

        // Check owner balance
        uint256 balanceAfter = address(creator).balance;
        assertEq(balanceAfter - balanceBefore, mintCost);

        // 2. Alice transfers the token to Bob. The URI should change
        vm.prank(alice);
        token.transferFrom(alice, bob, tokenId);
        string memory bobURI = token.tokenURI(tokenId);
        string memory expectedBobURI = string(abi.encodePacked(baseURI, "2.json"));
        assertEq(bobURI, expectedBobURI);
    }

    function testBatchMint() public {
        // 1. Alice mints all tokens
        vm.prank(alice);
        extension.mintBatch{value: mintCost * maxSupply}(address(token), uint16(maxSupply));
        assertEq(token.balanceOf(alice), maxSupply);

        // 2. Cannot mint anymore
        vm.prank(alice);
        vm.expectRevert("max supply exceeded");
        extension.mintBatch{value: mintCost}(address(token), 1);
    }

    function testCannotMintDueToIncorrectFunds() public {
        vm.prank(alice);
        vm.expectRevert("insufficient or too many funds");
        extension.mint{value: mintCost - 1}(address(token));

        vm.prank(alice);
        vm.expectRevert("insufficient or too many funds");
        extension.mint{value: mintCost + 1}(address(token));

        vm.prank(alice);
        vm.expectRevert("insufficient or too many funds");
        extension.mintBatch{value: mintCost - 1}(address(token), 1);

        vm.prank(alice);
        vm.expectRevert("insufficient or too many funds");
        extension.mintBatch{value: mintCost + 1}(address(token), 1);
    }

    function testSetTokenURIs() public {
        // Alice mints a token
        vm.prank(alice);
        uint256 tokenId = extension.mint{value: mintCost}(address(token));
        string memory aliceURI = token.tokenURI(tokenId);
        string memory expectedAliceURI = string(abi.encodePacked(baseURI, "1.json"));
        assertEq(aliceURI, expectedAliceURI);

        // Set token URIs
        vm.prank(creator);
        uint256[] memory metadataIds = new uint256[](1);
        metadataIds[0] = 1;
        string[] memory tokenURIs = new string[](1);
        tokenURIs[0] = "ar://wowOverridenURI";
        extension.setTokenURIs(address(token), metadataIds, tokenURIs);

        // Alice's token uses the overriden URI
        assertEq(token.tokenURI(tokenId), tokenURIs[0]);

        // Overriden token URI can be cleaned up
        vm.prank(creator);
        tokenURIs[0] = "";
        extension.setTokenURIs(address(token), metadataIds, tokenURIs);
        string memory cleanedURI = token.tokenURI(tokenId);
        assertEq(cleanedURI, expectedAliceURI);

        // Cannot be called by others
        vm.prank(bob);
        vm.expectRevert("Ownable: caller is not the owner");
        extension.setTokenURIs(address(token), new uint256[](0), new string[](0));
    }

    function testTransferUpToMaxChange() public {
        // 1. Alice mints a token
        vm.prank(alice);
        uint256 tokenId = extension.mint{value: mintCost}(address(token));

        // 2. Token URI changes up to maxSupply
        address owner = alice;
        address recipient = bob;
        string memory lastURI;
        for (uint256 i = 0; i < maxSupply - 1; i++) {
            // Transfer from owner to recipient
            vm.prank(owner);
            token.transferFrom(owner, recipient, tokenId);

            // Check URI
            string memory expectedURI =
                string(abi.encodePacked(baseURI, Strings.toString(i + 2), ".json"));
            string memory uri = token.tokenURI(tokenId);
            assertEq(uri, expectedURI);

            // Update stuff
            owner = owner == alice ? bob : alice;
            recipient = recipient == alice ? bob : alice;
            lastURI = uri;
        }

        // 3. Token URI should not change after maxSupply
        vm.prank(owner);
        token.transferFrom(owner, recipient, tokenId);
        string memory finalURI = token.tokenURI(tokenId);
        string memory expectedFinalURI =
            string(abi.encodePacked(baseURI, Strings.toString(maxSupply), ".json"));
        assertEq(finalURI, expectedFinalURI);
        assertEq(finalURI, lastURI);
    }

    function testOnlyConfiguredTokenCanCallTransferCallback() public {
        // Token contract can call the callback
        vm.prank(address(token));
        extension.approveTransfer(address(token), alice, bob, 1);

        // Others cannot
        ERC721Creator token2 = new ERC721Creator("BEEPLE", "BEEPLE");
        vm.prank(address(token2));
        vm.expectRevert("extension not configured");
        extension.approveTransfer(address(token2), alice, bob, 1);
        vm.prank(address(token2));
        vm.expectRevert("extension not configured");
        extension.approveTransfer(address(token), alice, bob, 1);
    }

    function testTokenURIDoesNotWorkForUnconfiguredToken() public {
        ERC721Creator token2 = new ERC721Creator("BEEPLE", "BEEPLE");

        vm.prank(alice);
        vm.expectRevert("extension not configured");
        extension.tokenURI(address(token2), 1);
    }

    function testCannotCallSetApproveTransfer() public {
        // Creator can enable or disable transfer approvals
        vm.prank(creator);
        extension.setApproveTransfer(address(token), false);

        // Others cannot
        vm.prank(alice);
        vm.expectRevert("Ownable: caller is not the owner");
        extension.setApproveTransfer(address(token), false);
    }

    function testCannotCallSetExtensionConfig() public {
        // Creator can set extension config
        vm.prank(creator);
        extension.setExtensionConfig(address(token), "testURI", 24, 0.001 ether);

        // Others cannot
        vm.prank(alice);
        vm.expectRevert("Ownable: caller is not the owner");
        extension.setExtensionConfig(address(token), "testURI", 24, 0.001 ether);
    }

    function testCannotMintMoreThanMaxSupply() public {
        uint256 balanceBefore = address(creator).balance;

        // Mint up to maxSupply
        for (uint256 i = 0; i < maxSupply; i++) {
            vm.prank(alice);
            extension.mint{value: mintCost}(address(token));
        }
        assertEq(token.balanceOf(alice), maxSupply);

        // Check owner balance
        uint256 balanceAfter = address(creator).balance;
        assertEq(balanceAfter - balanceBefore, mintCost * maxSupply);

        // Cannot mint more
        vm.prank(alice);
        vm.expectRevert("mint complete");
        extension.mint{value: mintCost}(address(token));
    }

    function testSelfTransferDoesNotChangeURI() public {
        vm.startPrank(alice);
        uint256 tokenId = extension.mint{value: mintCost}(address(token));
        token.transferFrom(alice, alice, tokenId);
        assertEq(token.tokenURI(tokenId), string.concat(baseURI, "1.json"));

        // A transfer to someone else still changes it
        token.transferFrom(alice, bob, tokenId);
        vm.stopPrank();
        assertEq(token.tokenURI(tokenId), string.concat(baseURI, "2.json"));
    }

    function testCannotRenounceOwnership() public {
        vm.prank(creator);
        vm.expectRevert("cannot renounce ownership");
        extension.renounceOwnership();
        assertEq(extension.owner(), creator);
    }

    function testTransferredOwnershipMovesProceeds() public {
        vm.prank(creator);
        extension.transferOwnership(bob);

        uint256 balanceBefore = bob.balance;
        vm.prank(alice);
        extension.mint{value: mintCost}(address(token));
        assertEq(bob.balance - balanceBefore, mintCost);
    }

    function newReentrantOwner(uint256 cap, uint256 reentries)
        internal
        returns (ReentrantOwner owner, ERC721Creator token2)
    {
        owner = new ReentrantOwner();
        token2 = new ERC721Creator("BEEPLE", "BEEPLE");
        owner.configure(address(token2), cap, mintCost, reentries);
        token2.registerExtension(address(owner.extension()), "");
    }

    function testReentrantOwnerCannotMintMoreThanMaxSupply() public {
        (ReentrantOwner owner, ERC721Creator token2) = newReentrantOwner(1, 1);
        vm.prank(alice);
        vm.expectRevert("transfer failed");
        owner.start{value: mintCost}(0);
        assertEq(token2.balanceOf(address(owner)), 0);
    }

    function testReentrantOwnerCannotBatchMintMoreThanMaxSupply() public {
        (ReentrantOwner owner, ERC721Creator token2) = newReentrantOwner(5, 1);
        vm.prank(alice);
        vm.expectRevert("transfer failed");
        owner.start{value: mintCost * 3}(3);
        assertEq(token2.balanceOf(address(owner)), 0);
    }

    function testReentrantOwnerMintsAreCounted() public {
        (ReentrantOwner owner, ERC721Creator token2) = newReentrantOwner(3, 2);
        vm.prank(alice);
        owner.start{value: mintCost}(0);
        assertEq(token2.balanceOf(address(owner)), 3);
        assertEq(owner.extension().creatorsToMinted(address(token2)), 3);
    }

    function testReentrantMinterReverts() public {
        vm.prank(creator);
        extension.setExtensionConfig(address(token), baseURI, maxSupply, 0);
        ReentrantMinter minter = new ReentrantMinter(extension, address(token));
        vm.expectRevert("ReentrancyGuard: reentrant call");
        minter.start();
        assertEq(extension.creatorsToMinted(address(token)), 0);
    }

    function testNonPayableOwnerBlocksPaidMints() public {
        NonPayableOwner owner = new NonPayableOwner();
        ERC721Creator token2 = new ERC721Creator("BEEPLE", "BEEPLE");
        owner.configure(address(token2), mintCost);
        DynamicTokenURI extension2 = owner.extension();
        token2.registerExtension(address(extension2), "");

        vm.prank(alice);
        vm.expectRevert("transfer failed");
        extension2.mint{value: mintCost}(address(token2));
        assertEq(extension2.creatorsToMinted(address(token2)), 0);
    }

    function testMaxSupplyChangeMovesFinalArtwork() public {
        vm.prank(alice);
        uint256 tokenId = extension.mint{value: mintCost}(address(token));
        for (uint256 i = 0; i < 3; i++) {
            (address from, address to) = i % 2 == 0 ? (alice, bob) : (bob, alice);
            vm.prank(from);
            token.transferFrom(from, to, tokenId);
        }
        assertEq(token.tokenURI(tokenId), string.concat(baseURI, "4.json"));

        vm.startPrank(creator);
        extension.setExtensionConfig(address(token), baseURI, 2, mintCost);
        assertEq(token.tokenURI(tokenId), string.concat(baseURI, "2.json"));
        extension.setExtensionConfig(address(token), baseURI, maxSupply, mintCost);
        assertEq(token.tokenURI(tokenId), string.concat(baseURI, "4.json"));
        vm.stopPrank();
    }

    function testCreatorsAreIsolated() public {
        vm.startPrank(creator);
        ERC721Creator token2 = new ERC721Creator("BEEPLE", "BEEPLE");
        extension.setExtensionConfig(address(token2), "ipfs://two/", 3, 0);
        token2.registerExtension(address(extension), "");
        vm.stopPrank();

        vm.startPrank(alice);
        uint256 tokenId = extension.mint{value: mintCost}(address(token));
        uint256 tokenId2 = extension.mint(address(token2));
        assertEq(tokenId, tokenId2);
        token2.transferFrom(alice, bob, tokenId2);
        vm.stopPrank();

        assertEq(token.tokenURI(tokenId), string.concat(baseURI, "1.json"));
        assertEq(token2.tokenURI(tokenId2), "ipfs://two/2.json");
        assertEq(extension.creatorsToMinted(address(token)), 1);
        assertEq(extension.creatorsToMinted(address(token2)), 1);
    }

    function testBatchMintBoundary() public {
        vm.startPrank(alice);
        vm.expectRevert("max supply exceeded");
        extension.mintBatch{value: mintCost * (maxSupply + 1)}(
            address(token), uint16(maxSupply + 1)
        );

        extension.mintBatch{value: mintCost * (maxSupply - 1)}(
            address(token), uint16(maxSupply - 1)
        );
        vm.expectRevert("max supply exceeded");
        extension.mintBatch{value: mintCost * 2}(address(token), 2);
        extension.mintBatch{value: mintCost}(address(token), 1);
        vm.stopPrank();
        assertEq(token.balanceOf(alice), maxSupply);
    }

    function testFuzzMintAccounting(uint256 cap, uint256 cost, uint256 batch, uint256 singles)
        public
    {
        cap = bound(cap, 1, 30);
        cost = bound(cost, 0, 1 ether);
        batch = bound(batch, 1, 40);
        singles = bound(singles, 0, 10);
        vm.prank(creator);
        extension.setExtensionConfig(address(token), baseURI, cap, cost);
        vm.deal(alice, 50 ether);
        uint256 balanceBefore = creator.balance;

        uint256 minted;
        vm.startPrank(alice);
        if (batch > cap) vm.expectRevert("max supply exceeded");
        else minted = batch;
        extension.mintBatch{value: cost * batch}(address(token), uint16(batch));
        for (uint256 i = 0; i < singles; i++) {
            if (minted == cap) vm.expectRevert("mint complete");
            else ++minted;
            extension.mint{value: cost}(address(token));
        }
        vm.stopPrank();

        assertEq(token.balanceOf(alice), minted);
        assertEq(extension.creatorsToMinted(address(token)), minted);
        assertEq(creator.balance - balanceBefore, minted * cost);
        assertEq(address(extension).balance, 0);
    }
}
