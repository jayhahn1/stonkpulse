// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {StonkPulse} from "../src/StonkPulse.sol";

contract StonkPulseTest is Test {
    StonkPulse internal sp;
    address internal alice;
    address internal bob;

    function setUp() public {
        // Start at a clean UTC day boundary (2024-01-01 00:00:00 UTC) + 1 hour.
        vm.warp(1704067200 + 1 hours);
        sp = new StonkPulse();
        alice = makeAddr("alice");
        bob = makeAddr("bob");
    }

    // ------------------------------------------------------------------
    // 1) vote increments tally and points
    // ------------------------------------------------------------------
    function test_VoteIncrementsTallyAndPoints() public {
        vm.expectEmit(true, false, false, true, address(sp));
        emit StonkPulse.Voted(alice, "COIN", true, "wagmi");
        vm.prank(alice);
        sp.vote("COIN", true, "wagmi");

        (uint256 bulls, uint256 bears) = sp.getTally("COIN");
        assertEq(bulls, 1);
        assertEq(bears, 0);
        assertEq(sp.points(alice), 1);
        assertEq(sp.streak(alice), 1);
        assertEq(sp.currentStreak(alice), 1);
        assertEq(sp.takesCount(), 1);

        vm.prank(bob);
        sp.vote("COIN", false, "ngmi");

        (bulls, bears) = sp.getTally("COIN");
        assertEq(bulls, 1);
        assertEq(bears, 1);
        assertEq(sp.points(bob), 1);
        assertEq(sp.takesCount(), 2);

        // Different ticker same day is allowed.
        vm.prank(alice);
        sp.vote("NVDA", true, "");
        assertEq(sp.points(alice), 2);
        assertEq(sp.streak(alice), 1);
    }

    function test_RevertWhen_TickerNotListed() public {
        string memory t = "ZZZZ";
        vm.expectRevert(abi.encodeWithSelector(StonkPulse.TickerNotListed.selector, t));
        vm.prank(alice);
        sp.vote(t, true, "hi");
    }

    // ------------------------------------------------------------------
    // 2) second vote same ticker same day reverts
    // ------------------------------------------------------------------
    function test_RevertWhen_SecondVoteSameTickerSameDay() public {
        string memory t = "COIN";

        assertTrue(sp.canVote(alice, t));
        vm.prank(alice);
        sp.vote(t, true, "first");
        assertFalse(sp.canVote(alice, t));

        vm.expectRevert(abi.encodeWithSelector(StonkPulse.AlreadyVotedToday.selector, t));
        vm.prank(alice);
        sp.vote(t, false, "second");

        // Still same UTC day near the end of the day.
        vm.warp((block.timestamp / 1 days) * 1 days + 1 days - 1);
        vm.expectRevert(abi.encodeWithSelector(StonkPulse.AlreadyVotedToday.selector, t));
        vm.prank(alice);
        sp.vote(t, false, "late");

        // Next UTC day works again.
        vm.warp(block.timestamp + 1);
        assertTrue(sp.canVote(alice, t));
        vm.prank(alice);
        sp.vote(t, false, "new day");
        assertEq(sp.points(alice), 2);
    }

    // ------------------------------------------------------------------
    // 3) note > 140 bytes reverts
    // ------------------------------------------------------------------
    function test_RevertWhen_NoteTooLong() public {
        string memory ok = _repeat("a", 140);
        string memory tooLong = _repeat("a", 141);

        vm.prank(alice);
        sp.vote("COIN", true, ok);
        assertEq(sp.takesCount(), 1);

        vm.expectRevert(abi.encodeWithSelector(StonkPulse.NoteTooLong.selector, uint256(141)));
        vm.prank(alice);
        sp.vote("NVDA", true, tooLong);
        assertEq(sp.takesCount(), 1);
    }

    // ------------------------------------------------------------------
    // 4) addTicker works and rejects duplicates / lowercase / bad input
    // ------------------------------------------------------------------
    function test_AddTicker() public {
        assertEq(sp.tickerCount(), 6);

        vm.expectEmit(false, false, false, true, address(sp));
        emit StonkPulse.TickerAdded("PLTR");
        vm.prank(alice);
        sp.addTicker("PLTR");

        assertEq(sp.tickerCount(), 7);
        assertTrue(sp.isListed("PLTR"));
        string[] memory list = sp.getTickers();
        assertEq(list[6], "PLTR");

        vm.prank(bob);
        sp.vote("PLTR", true, "palantir szn");
        (uint256 bulls,) = sp.getTally("PLTR");
        assertEq(bulls, 1);

        string memory dup = "PLTR";
        vm.expectRevert(abi.encodeWithSelector(StonkPulse.TickerAlreadyListed.selector, dup));
        sp.addTicker(dup);

        string memory lower = "pltr";
        vm.expectRevert(abi.encodeWithSelector(StonkPulse.InvalidTicker.selector, lower));
        sp.addTicker(lower);

        string memory empty = "";
        vm.expectRevert(abi.encodeWithSelector(StonkPulse.InvalidTicker.selector, empty));
        sp.addTicker(empty);

        string memory tooLong = "ABCDEFG";
        vm.expectRevert(abi.encodeWithSelector(StonkPulse.InvalidTicker.selector, tooLong));
        sp.addTicker(tooLong);

        string memory digit = "AB1";
        vm.expectRevert(abi.encodeWithSelector(StonkPulse.InvalidTicker.selector, digit));
        sp.addTicker(digit);

        assertEq(sp.tickerCount(), 7);
    }

    function test_AddTickerCapAt50() public {
        uint256 start = sp.tickerCount();
        for (uint256 i = 0; i < 50 - start; i++) {
            sp.addTicker(_genTicker(i));
        }
        assertEq(sp.tickerCount(), 50);

        vm.expectRevert(StonkPulse.TooManyTickers.selector);
        sp.addTicker("LAST");
    }

    // ------------------------------------------------------------------
    // 5) streak increments across days (vm.warp)
    // ------------------------------------------------------------------
    function test_StreakAcrossDays() public {
        // Day 1
        vm.prank(alice);
        sp.vote("COIN", true, "d1");
        assertEq(sp.streak(alice), 1);
        assertEq(sp.points(alice), 1);

        // Day 2
        vm.warp(block.timestamp + 1 days);
        vm.prank(alice);
        sp.vote("COIN", true, "d2");
        assertEq(sp.streak(alice), 2);
        assertEq(sp.points(alice), 2);

        // Day 3: prior streak is 2 -> no bonus
        vm.warp(block.timestamp + 1 days);
        vm.prank(alice);
        sp.vote("COIN", true, "d3");
        assertEq(sp.streak(alice), 3);
        assertEq(sp.points(alice), 3);

        // Day 3, second ticker: prior streak is 3 -> bonus, streak unchanged
        vm.prank(alice);
        sp.vote("NVDA", false, "d3b");
        assertEq(sp.streak(alice), 3);
        assertEq(sp.points(alice), 5);

        // Day 4: prior streak 3 and alive -> bonus
        vm.warp(block.timestamp + 1 days);
        vm.prank(alice);
        sp.vote("COIN", true, "d4");
        assertEq(sp.streak(alice), 4);
        assertEq(sp.points(alice), 7);
        assertEq(sp.currentStreak(alice), 4);

        // Skip day 5 -> streak broken
        vm.warp(block.timestamp + 2 days);
        assertEq(sp.currentStreak(alice), 0);
        assertEq(sp.streak(alice), 4); // stored value is stale until next vote

        // Day 6: broken streak -> no bonus, reset to 1
        vm.prank(alice);
        sp.vote("COIN", true, "d6");
        assertEq(sp.streak(alice), 1);
        assertEq(sp.points(alice), 8);
        assertEq(sp.currentStreak(alice), 1);
    }

    // ------------------------------------------------------------------
    // getRecentTakes ordering
    // ------------------------------------------------------------------
    function test_GetRecentTakesNewestFirst() public {
        StonkPulse.Take[] memory empty = sp.getRecentTakes(10);
        assertEq(empty.length, 0);

        vm.prank(alice);
        sp.vote("COIN", true, "one");
        vm.prank(bob);
        sp.vote("NVDA", false, "two");
        vm.warp(block.timestamp + 10);
        vm.prank(alice);
        sp.vote("TSLA", true, "three");

        StonkPulse.Take[] memory r = sp.getRecentTakes(10);
        assertEq(r.length, 3);

        assertEq(r[0].voter, alice);
        assertEq(r[0].ticker, "TSLA");
        assertTrue(r[0].bull);
        assertEq(r[0].note, "three");
        assertEq(uint256(r[0].timestamp), block.timestamp);

        assertEq(r[1].voter, bob);
        assertEq(r[1].ticker, "NVDA");
        assertFalse(r[1].bull);
        assertEq(r[1].note, "two");

        assertEq(r[2].voter, alice);
        assertEq(r[2].ticker, "COIN");
        assertEq(r[2].note, "one");

        StonkPulse.Take[] memory r2 = sp.getRecentTakes(2);
        assertEq(r2.length, 2);
        assertEq(r2[0].ticker, "TSLA");
        assertEq(r2[1].ticker, "NVDA");

        StonkPulse.Take[] memory r0 = sp.getRecentTakes(0);
        assertEq(r0.length, 0);
    }

    function test_GetRecentTakesCappedAt50() public {
        address lastVoter;
        for (uint256 i = 0; i < 55; i++) {
            address v = address(uint160(0x1000 + i));
            vm.prank(v);
            sp.vote("COIN", i % 2 == 0, "");
            lastVoter = v;
        }
        assertEq(sp.takesCount(), 55);

        StonkPulse.Take[] memory r = sp.getRecentTakes(1000);
        assertEq(r.length, 50);
        assertEq(r[0].voter, lastVoter);
        assertEq(r[49].voter, address(uint160(0x1000 + 5)));
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------
    function _repeat(bytes1 c, uint256 n) internal pure returns (string memory) {
        bytes memory b = new bytes(n);
        for (uint256 i = 0; i < n; i++) {
            b[i] = c;
        }
        return string(b);
    }

    /// @dev Generates unique 3-letter tickers "AAX", "ABX", ... that never collide with seeds.
    function _genTicker(uint256 i) internal pure returns (string memory) {
        bytes memory b = new bytes(3);
        b[0] = bytes1(uint8(65 + (i / 26)));
        b[1] = bytes1(uint8(65 + (i % 26)));
        b[2] = "X";
        return string(b);
    }
}
