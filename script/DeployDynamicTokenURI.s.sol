// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import {Script, console2} from "forge-std/Script.sol";

import {DynamicTokenURI} from "../src/DynamicTokenURI.sol";

/// @notice Deploys `DynamicTokenURI` and records confirmed deployments under `deployments/`.
contract DeployDynamicTokenURI is Script {
    function run() external returns (DynamicTokenURI extension) {
        vm.broadcast();
        extension = new DynamicTokenURI();
        console2.log("extension", address(extension));
    }

    /// @notice Records a confirmed deployment from this chain's latest broadcast, without a wallet.
    /// @dev Run separately after broadcasting: `run` executes before transactions have been mined.
    function record() external returns (string memory) {
        return record(
            string.concat(
                vm.projectRoot(),
                "/broadcast/DeployDynamicTokenURI.s.sol/",
                vm.toString(block.chainid),
                "/run-latest.json"
            )
        );
    }

    /// @notice Records an earlier deployment from a saved broadcast file.
    function record(string memory broadcastPath) public returns (string memory) {
        return _record(vm.readFile(broadcastPath));
    }

    function _record(string memory broadcastJson) internal returns (string memory) {
        require(vm.parseJsonUint(broadcastJson, ".chain") == block.chainid, "wrong broadcast chain");
        bytes32 transactionHash = vm.parseJsonBytes32(broadcastJson, ".transactions[0].hash");
        require(
            vm.keyExists(broadcastJson, ".receipts[0].transactionHash"), "deployment is not mined"
        );
        require(vm.parseJsonUint(broadcastJson, ".receipts[0].status") == 1, "deployment reverted");
        require(
            vm.parseJsonBytes32(broadcastJson, ".receipts[0].transactionHash") == transactionHash,
            "wrong deployment receipt"
        );

        uint256 blockNumber = vm.parseJsonUint(broadcastJson, ".receipts[0].blockNumber");
        require(blockNumber <= block.number, "deployment is ahead of fork");
        bytes32 blockHash = vm.parseJsonBytes32(broadcastJson, ".receipts[0].blockHash");
        // Only the last 256 block hashes are available, so older deployments skip this check.
        bytes32 canonicalBlock = blockhash(blockNumber);
        require(
            canonicalBlock == bytes32(0) || canonicalBlock == blockHash,
            "deployment block is not canonical"
        );

        require(
            keccak256(vm.parseJsonBytes(broadcastJson, ".transactions[0].transaction.input"))
                == keccak256(type(DynamicTokenURI).creationCode),
            "deployment input does not match current build"
        );
        address extension = vm.parseJsonAddress(broadcastJson, ".receipts[0].contractAddress");
        require(
            extension.codehash == keccak256(type(DynamicTokenURI).runtimeCode),
            "extension does not match current build"
        );
        address deployer = vm.parseJsonAddress(broadcastJson, ".transactions[0].transaction.from");

        string memory object = "extensionDeployment";
        vm.serializeJson(object, "{}");
        vm.serializeUint(object, "chainId", block.chainid);
        vm.serializeAddress(object, "extension", extension);
        vm.serializeBytes32(object, "extensionRuntimeCodeHash", extension.codehash);
        vm.serializeBytes32(object, "transactionHash", transactionHash);
        vm.serializeUint(object, "blockNumber", blockNumber);
        vm.serializeBytes32(object, "blockHash", blockHash);
        vm.serializeString(object, "sourceCommit", vm.parseJsonString(broadcastJson, ".commit"));
        vm.serializeAddress(object, "deployer", deployer);
        // The constructor makes the deployer the owner.
        string memory json = vm.serializeAddress(object, "initialOwner", deployer);
        return _writeRecord(json, extension);
    }

    function _writeRecord(string memory json, address extension)
        internal
        virtual
        returns (string memory path)
    {
        string memory directory =
            string.concat(vm.projectRoot(), "/deployments/", vm.toString(block.chainid));
        vm.createDir(directory, true);
        path = string.concat(directory, "/", vm.toString(extension), ".json");
        vm.writeJson(json, path);
        console2.log("deployment record", path);
    }
}
