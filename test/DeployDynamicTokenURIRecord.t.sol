// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import {Test} from "forge-std/Test.sol";

import {DeployDynamicTokenURI} from "../script/DeployDynamicTokenURI.s.sol";
import {DynamicTokenURI} from "../src/DynamicTokenURI.sol";

contract DeploymentRecorder is DeployDynamicTokenURI {
    string public recordedJson;

    function recordJson(string memory broadcastJson) external returns (string memory) {
        return _record(broadcastJson);
    }

    function _writeRecord(string memory json, address) internal override returns (string memory) {
        recordedJson = json;
        return "deployment.json";
    }
}

contract DeployDynamicTokenURIRecordTest is Test {
    DeploymentRecorder recorder;
    DynamicTokenURI extension;
    address deployer = address(0xdE10);
    bytes32 transactionHash = keccak256("deployment transaction");
    bytes32 deploymentBlockHash;

    function setUp() public {
        vm.roll(100);
        deploymentBlockHash = blockhash(42);
        recorder = new DeploymentRecorder();
        vm.prank(deployer);
        extension = new DynamicTokenURI();
    }

    function broadcastWith(bytes memory input, string memory receipts)
        internal
        view
        returns (string memory)
    {
        return string.concat(
            '{"chain":31337,"commit":"75a93d1","transactions":[{"hash":"',
            vm.toString(transactionHash),
            '","transaction":{"from":"',
            vm.toString(deployer),
            '","input":"',
            vm.toString(input),
            '"}}],"receipts":[',
            receipts,
            "]}"
        );
    }

    function receipt(string memory status, bytes32 hash) internal view returns (string memory) {
        return string.concat(
            '{"status":"',
            status,
            '","transactionHash":"',
            vm.toString(hash),
            '","blockNumber":"0x2a","blockHash":"',
            vm.toString(deploymentBlockHash),
            '","contractAddress":"',
            vm.toString(address(extension)),
            '"}'
        );
    }

    function confirmedBroadcast() internal view returns (string memory) {
        return broadcastWith(type(DynamicTokenURI).creationCode, receipt("0x1", transactionHash));
    }

    function assertRejected(string memory broadcastJson, bytes memory reason) internal {
        vm.expectRevert(reason);
        recorder.recordJson(broadcastJson);
        assertEq(recorder.recordedJson(), "");
    }

    function testRecordsConfirmedDeployment() public {
        assertEq(recorder.recordJson(confirmedBroadcast()), "deployment.json");
        string memory json = recorder.recordedJson();
        assertEq(vm.parseJsonUint(json, ".chainId"), 31_337);
        assertEq(vm.parseJsonUint(json, ".blockNumber"), 42);
        assertEq(vm.parseJsonBytes32(json, ".blockHash"), deploymentBlockHash);
        assertEq(vm.parseJsonBytes32(json, ".transactionHash"), transactionHash);
        assertEq(vm.parseJsonAddress(json, ".extension"), address(extension));
        assertEq(
            vm.parseJsonBytes32(json, ".extensionRuntimeCodeHash"), address(extension).codehash
        );
        assertEq(vm.parseJsonAddress(json, ".deployer"), deployer);
        assertEq(vm.parseJsonAddress(json, ".initialOwner"), deployer);
        assertEq(vm.parseJsonString(json, ".sourceCommit"), "75a93d1");
    }

    function testRejectsWrongChain() public {
        vm.chainId(1);
        assertRejected(confirmedBroadcast(), "wrong broadcast chain");
    }

    function testRejectsPendingDeployment() public {
        assertRejected(
            broadcastWith(type(DynamicTokenURI).creationCode, ""), "deployment is not mined"
        );
    }

    function testRejectsRevertedDeployment() public {
        assertRejected(
            broadcastWith(type(DynamicTokenURI).creationCode, receipt("0x0", transactionHash)),
            "deployment reverted"
        );
    }

    function testRejectsReceiptOfAnotherTransaction() public {
        assertRejected(
            broadcastWith(type(DynamicTokenURI).creationCode, receipt("0x1", keccak256("other"))),
            "wrong deployment receipt"
        );
    }

    function testRejectsDeploymentAheadOfFork() public {
        vm.roll(41);
        assertRejected(confirmedBroadcast(), "deployment is ahead of fork");
    }

    function testRejectsNoncanonicalBlock() public {
        deploymentBlockHash = keccak256("different block");
        assertRejected(confirmedBroadcast(), "deployment block is not canonical");
    }

    function testRejectsDifferentDeploymentBytecode() public {
        assertRejected(
            broadcastWith(hex"1234", receipt("0x1", transactionHash)),
            "deployment input does not match current build"
        );
    }

    function testRejectsDifferentDeployedCode() public {
        vm.etch(address(extension), hex"00fe");
        assertRejected(confirmedBroadcast(), "extension does not match current build");
    }
}
