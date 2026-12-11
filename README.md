# StonkPulse

Daily bull/bear sentiment votes on listed stock tickers, with points and streaks — a Base Sepolia testnet social game.

**Live app:** https://jayhahn1.github.io/stonkpulse/
**Contract (Base Sepolia):** [`0x600004ed6aF6E2608974EdB62410506CE5DcA4B2`](https://sepolia.basescan.org/address/0x600004ed6aF6E2608974EdB62410506CE5DcA4B2) (deploy tx `559245d35a36699b81dd1dd95870e3cf396561bd2c57461284411f6b9e80ecf5`)
**Explorer:** https://sepolia.basescan.org/address/0x600004ed6aF6E2608974EdB62410506CE5DcA4B2
**Source verified (Sourcify, exact match):** https://repo.sourcify.dev/84532/0x600004ed6aF6E2608974EdB62410506CE5DcA4B2
**First onchain vote:** `0x5a3b90e12c964e3101b70cadc50d13703c2e958c7af759dfa7d033b31db6b6ac`

## How it works

- Pick a listed ticker and post a bull or bear take with a short note (max 140 bytes).
- One vote per voter per ticker per UTC day. Each vote earns 1 point; a vote on a day that keeps a streak of 3+ alive earns a bonus point.
- Streaks count consecutive UTC days with at least one vote.
- Anyone can list a new ticker (1-6 chars, A-Z, max 50 tickers).

## Layout

```
index.html            single-file frontend (ethers v6 from CDN)
src/StonkPulse.sol    contract (no imports, constructor takes no arguments)
test/StonkPulse.t.sol Foundry tests
deploy.sh             forge build + test + create
foundry.toml          solc 0.8.24, optimizer 200 runs, evm version paris
```

## Build and test

```bash
curl -L https://foundry.paradigm.xyz | bash && foundryup
forge install foundry-rs/forge-std
forge build
forge test -vv
```

## Deploy (Base Sepolia, chain id 84532)

```bash
forge create src/StonkPulse.sol:StonkPulse --rpc-url https://sepolia.base.org --private-key $PRIVATE_KEY --broadcast
```

Then set `CONTRACT_ADDRESS` in `index.html` to the deployed address.

## Contract API

- `vote(string ticker, bool bull, string note)`
- `addTicker(string ticker)`
- `getTickers()`, `tickerCount()`, `isListed(string)`, `getTally(string)`
- `getRecentTakes(uint256 n)`, `takesCount()`
- `canVote(address, string)`, `currentStreak(address)`, `currentDay()`, `points(address)`, `streak(address)`

## License

MIT
