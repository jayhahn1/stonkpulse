#!/usr/bin/env python3
"""Local smoke test of the compiled StonkPulse bytecode on an eth-tester (py-evm) chain.

No network, no real key: verifies the deployed bytecode we intend to send to
Base Sepolia actually behaves (constructor tickers, voting, points, streaks,
one-vote-per-day guard, addTicker validation, recent takes, views).
"""
import json
import os
import time

from eth_tester import EthereumTester
from web3 import Web3
from web3.providers.eth_tester import EthereumTesterProvider

HERE = os.path.dirname(os.path.abspath(__file__))
abi = json.load(open(os.path.join(HERE, "StonkPulse.abi.json")))
bytecode = "0x" + open(os.path.join(HERE, "StonkPulse.bin")).read().strip()

w3 = Web3(EthereumTesterProvider(EthereumTester()))
acct = w3.eth.accounts[0]
acct2 = w3.eth.accounts[1]


def send(fn, frm=acct):
    """Send and return the receipt. eth-tester reports a reverted call as status 0."""
    try:
        tx = fn.transact({"from": frm, "gas": 3_000_000})
    except Exception as e:  # some builds raise instead of returning status 0
        return e
    return w3.eth.wait_for_transaction_receipt(tx)


def reverted(res):
    return isinstance(res, Exception) or res.status == 0


def ok(label, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + label + (" " + str(extra) if extra else ""))
    return cond


results = []
C = w3.eth.contract(abi=abi, bytecode=bytecode)
r = w3.eth.wait_for_transaction_receipt(C.constructor().transact({"from": acct, "gas": 6_000_000}))
results.append(ok("deploy", r.status == 1, r.contractAddress))
c = w3.eth.contract(address=r.contractAddress, abi=abi)

results.append(ok("tickers at deploy", c.functions.getTickers().call() == ["COIN", "NVDA", "TSLA", "AAPL", "HOOD", "GME"], c.functions.getTickers().call()))
results.append(ok("tickerCount", c.functions.tickerCount().call() == 6))
results.append(ok("isListed NVDA", c.functions.isListed("NVDA").call() is True))
results.append(ok("isListed lower-case rejected", c.functions.isListed("nvda").call() is False))
results.append(ok("canVote before", c.functions.canVote(acct, "NVDA").call() is True))

# first vote: +1 point, streak 1
rr = send(c.functions.vote("NVDA", True, "to the moon"), acct)
results.append(ok("vote status", rr.status == 1))
results.append(ok("tally bulls=1", list(c.functions.getTally("NVDA").call()) == [1, 0], c.functions.getTally("NVDA").call()))
results.append(ok("points=1", c.functions.points(acct).call() == 1, c.functions.points(acct).call()))
results.append(ok("streak=1", c.functions.streak(acct).call() == 1))
results.append(ok("currentStreak=1", c.functions.currentStreak(acct).call() == 1))

# same day, same ticker again -> revert
results.append(ok("double vote blocked", reverted(send(c.functions.vote("NVDA", False, "flip"), acct))))

# same day, different ticker -> allowed, streak stays 1, points 2
send(c.functions.vote("TSLA", False, "overvalued"), acct)
results.append(ok("points=2 after 2nd ticker", c.functions.points(acct).call() == 2))
results.append(ok("streak still 1", c.functions.streak(acct).call() == 1))

# second account
send(c.functions.vote("NVDA", False, "puts"), acct2)
results.append(ok("tally (1,1)", list(c.functions.getTally("NVDA").call()) == [1, 1], c.functions.getTally("NVDA").call()))

# note too long (141 bytes)
results.append(ok("note length guard", reverted(send(c.functions.vote("AAPL", True, "x" * 141), acct))))
results.append(ok("140-byte note accepted", not reverted(send(c.functions.vote("AAPL", True, "y" * 140), acct))))

# unlisted ticker
results.append(ok("unlisted guard", reverted(send(c.functions.vote("MSFT", True, "hi"), acct))))

# addTicker
send(c.functions.addTicker("MSFT"), acct)
results.append(ok("addTicker MSFT", c.functions.isListed("MSFT").call() is True))
results.append(ok("tickerCount 7", c.functions.tickerCount().call() == 7))
for bad in ["", "TOOLONG", "msft2", "AA-BB"]:
    results.append(ok(f"invalid ticker rejected {bad!r}", reverted(send(c.functions.addTicker(bad), acct))))
results.append(ok("duplicate ticker rejected", reverted(send(c.functions.addTicker("MSFT"), acct))))

# recent takes newest first
takes = c.functions.getRecentTakes(10).call()
results.append(ok("takes count", c.functions.takesCount().call() == 4, c.functions.takesCount().call()))
results.append(ok("newest take first", takes[0][1] == "AAPL" and takes[0][2] is True, takes[0][1]))
results.append(ok("take note kept", takes[0][3] == "y" * 140))
results.append(ok("previous take is acct2 puts", takes[1][1] == "NVDA" and takes[1][3] == "puts", (takes[1][1], takes[1][3])))
results.append(ok("getRecentTakes caps", len(c.functions.getRecentTakes(200).call()) == 4))

# next day: streak continues, bonus applies at >=3
tester = w3.provider.ethereum_tester
def day(n):
    tester.time_travel(int(w3.eth.get_block("latest").timestamp) + n * 86400)
day(1)
send(c.functions.vote("NVDA", True, "day2"), acct)
results.append(ok("streak=2 next day", c.functions.streak(acct).call() == 2, c.functions.streak(acct).call()))
day(1)
send(c.functions.vote("NVDA", True, "day3"), acct)
results.append(ok("streak=3 day3", c.functions.streak(acct).call() == 3, c.functions.streak(acct).call()))
points_before = c.functions.points(acct).call()
day(1)
send(c.functions.vote("NVDA", True, "day4"), acct)
results.append(ok("streak bonus on day4 (prior streak 3)", c.functions.points(acct).call() == points_before + 2,
                  c.functions.points(acct).call() - points_before))
# missed day resets
day(3)
send(c.functions.vote("NVDA", True, "after gap"), acct)
results.append(ok("streak resets after missed day", c.functions.streak(acct).call() == 1, c.functions.streak(acct).call()))
results.append(ok("currentDay view", c.functions.currentDay().call() == int(w3.eth.get_block("latest").timestamp) // 86400))

print()
print(f"{sum(results)}/{len(results)} checks passed")
raise SystemExit(0 if all(results) else 1)
