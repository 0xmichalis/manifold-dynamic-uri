# Manifold extension for dynamic URIs

`DynamicTokenURI` is a Manifold extension that enables dynamic token URIs
for a Manifold creator contract. Specifically, when a token is transferred
between wallets, the URI changes. [Foundry](https://book.getfoundry.sh/) is
used to build, test, and deploy the contract.

## Build

```console
$ forge install
$ forge build
$ forge test
$ forge fmt
```

## Deploy

Set `ETHEREUM_RPC_URL` and `ETHERSCAN_API_KEY`, and import the deployer key once
with `cast wallet import deployer --interactive`.

```sh
forge script --root . script/DeployDynamicTokenURI.s.sol --rpc-url ethereum --account deployer --broadcast --verify
```

After the deployment confirms, generate its public record with the same build:

```sh
forge script --root . script/DeployDynamicTokenURI.s.sol --sig "record()" --rpc-url ethereum
```

This read-only step needs no wallet. It reads the latest broadcast file, requires
a successful receipt and checks the deployment input and the deployed code against
the current build. Commit the resulting `deployments/<chain-id>/<extension-address>.json`.
Records describe deployment-time values, including the initial owner. The broadcast
directory stays local.

| Chain | Extension | Source |
| --- | --- | --- |
| Ethereum | [`0x4b2c41c7A8e5Ddf666F08ac5dd4091936A169Aa0`](deployments/1/0x4b2c41c7A8e5Ddf666F08ac5dd4091936A169Aa0.json) | [`35c32db`](https://github.com/0xmichalis/manifold-dynamic-uri/tree/35c32dbfaec14288b39d15b548ed9e00221c651e) |

The Ethereum deployment predates batch minting and the handling of self-transfers,
owner reentrancy and renounced ownership in the current source.

### Configure the extension

Then call `setExtensionConfig()` to configure the following parameters
for a creator contract:
* `baseURI`: base URI to be used for all tokens minted by the extension
* `maxSupply`: the number of artworks and also the maximum number of tokens
to be minted by the extension
* `mintCost`: the cost of minting. Can be zero.

Changing `maxSupply` later moves both limits: lowering it can move tokens back to
an earlier artwork, and raising it reopens minting and lets finished tokens change
again. Mint payments go straight to the extension's owner, so an owner that cannot
receive ETH blocks paid mints.

Once the extension is deployed, it can be registered in the creator contract
by calling `registerExtension()` in the creator contract.

### Configure token URIs

By default it is assumed that the metadata directory follows a specific structure:
```console
.
└──<baseURI>
   ├── 1.json
   ├── 2.json
   ├── ...
   └── <maxSupply>.json
```
eg., the token URI for a token without any transfers will be `${baseURI}1.json`,
the token URI for a token with a single transfer will be `${baseURI}2.json`, etc.
Transfers to the current holder do not count, but moves between two wallets of the
same holder do.

In case the metadata files are not named after numbers indexed from 1 up to the
maximum supply of artworks, `setTokenURIs()` can be called on the extension to
map the numbers to fully qualified token URIs,
eg., `setTokenURIs(creatorContract,[1,2,..],["ar://bla420", "ar://bla69",...])`
will force tokens without a transfer to point to `"ar://bla420"`, tokens with a
single transfer to point to `"ar://bla69"`, etc.

## Manifold extensions

Learn more about Manifold extensions:
* [developing](https://docs.manifold.xyz/v/manifold-for-developers/smart-contracts/manifold-creator/contracts/extensions)
* [deploying](https://docs.manifold.xyz/v/manifold-for-developers/smart-contracts/manifold-creator/contracts/extensions/extensions-deployment-guide)
