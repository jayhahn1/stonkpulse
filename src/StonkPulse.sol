// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title StonkPulse
/// @notice Daily bull/bear sentiment votes on listed stock tickers, with points and streaks.
/// @dev No imports. Base Sepolia hackathon build.
contract StonkPulse {
    // ---------------------------------------------------------------------
    // Types
    // ---------------------------------------------------------------------

    struct Take {
        address voter;
        string ticker;
        bool bull;
        string note;
        uint64 timestamp;
    }

    // ---------------------------------------------------------------------
    // Constants
    // ---------------------------------------------------------------------

    uint256 public constant MAX_TICKERS = 50;
    uint256 public constant MAX_TICKER_LENGTH = 6;
    uint256 public constant MAX_NOTE_BYTES = 140;
    uint256 public constant MAX_RECENT_TAKES = 50;
    uint256 public constant STREAK_BONUS_THRESHOLD = 3;

    // ---------------------------------------------------------------------
    // Storage
    // ---------------------------------------------------------------------

    string[] private _tickers;
    mapping(bytes32 => bool) private _listed;

    mapping(bytes32 => uint256) private _bulls;
    mapping(bytes32 => uint256) private _bears;

    /// @dev voter => tickerHash => (UTC day index + 1) of last vote on that ticker. 0 = never.
    mapping(address => mapping(bytes32 => uint256)) private _lastVoteDayPlusOne;

    /// @dev voter => (UTC day index + 1) of last vote on any ticker. 0 = never.
    mapping(address => uint256) private _lastActiveDayPlusOne;

    /// @notice Total points earned by each voter.
    mapping(address => uint256) public points;

    /// @notice Stored streak (consecutive UTC days with at least one vote) as of the voter's last vote.
    /// @dev May be stale if the voter missed a day; use currentStreak() for the live value.
    mapping(address => uint256) public streak;

    Take[] private _takes;

    // ---------------------------------------------------------------------
    // Events
    // ---------------------------------------------------------------------

    event Voted(address indexed voter, string ticker, bool bull, string note);
    event TickerAdded(string ticker);

    // ---------------------------------------------------------------------
    // Errors
    // ---------------------------------------------------------------------

    error TickerNotListed(string ticker);
    error NoteTooLong(uint256 length);
    error AlreadyVotedToday(string ticker);
    error InvalidTicker(string ticker);
    error TickerAlreadyListed(string ticker);
    error TooManyTickers();

    // ---------------------------------------------------------------------
    // Constructor
    // ---------------------------------------------------------------------

    constructor() {
        _addTicker("COIN");
        _addTicker("NVDA");
        _addTicker("TSLA");
        _addTicker("AAPL");
        _addTicker("HOOD");
        _addTicker("GME");
    }

    // ---------------------------------------------------------------------
    // Mutating functions
    // ---------------------------------------------------------------------

    /// @notice Cast a daily bull/bear vote on a listed ticker with a short note.
    /// @dev Points rule:
    ///      - Every successful vote earns +1 point.
    ///      - +1 bonus point if the voter's streak BEFORE this vote is >= 3 AND that streak is
    ///        still alive (the voter's last vote was today or yesterday, UTC). A broken streak
    ///        never earns a bonus. Example: votes on days 1,2,3 -> the first vote on day 3 sees
    ///        a prior streak of 2 (no bonus); any later vote on day 3 or a vote on day 4 sees a
    ///        prior streak of 3 (bonus).
    ///      Streak rule:
    ///      - First vote of a UTC day that directly follows the previous active day: streak + 1.
    ///      - Additional votes on the same UTC day: streak unchanged.
    ///      - First vote after missing one or more UTC days (or first vote ever): streak = 1.
    function vote(string calldata ticker, bool bull, string calldata note) external {
        bytes32 h = keccak256(bytes(ticker));
        if (!_listed[h]) revert TickerNotListed(ticker);

        uint256 noteLen = bytes(note).length;
        if (noteLen > MAX_NOTE_BYTES) revert NoteTooLong(noteLen);

        uint256 todayP1 = _today() + 1;
        if (_lastVoteDayPlusOne[msg.sender][h] == todayP1) revert AlreadyVotedToday(ticker);
        _lastVoteDayPlusOne[msg.sender][h] = todayP1;

        uint256 lastP1 = _lastActiveDayPlusOne[msg.sender];
        uint256 priorStreak = streak[msg.sender];
        bool sameDay = lastP1 == todayP1;
        bool alive = lastP1 != 0 && (sameDay || lastP1 + 1 == todayP1);

        uint256 earned = 1;
        if (alive && priorStreak >= STREAK_BONUS_THRESHOLD) {
            earned += 1;
        }
        points[msg.sender] += earned;

        if (!sameDay) {
            streak[msg.sender] = alive ? priorStreak + 1 : 1;
            _lastActiveDayPlusOne[msg.sender] = todayP1;
        }

        if (bull) {
            _bulls[h] += 1;
        } else {
            _bears[h] += 1;
        }

        _takes.push(
            Take({voter: msg.sender, ticker: ticker, bull: bull, note: note, timestamp: uint64(block.timestamp)})
        );

        emit Voted(msg.sender, ticker, bull, note);
    }

    /// @notice List a new ticker. 1-6 chars, uppercase A-Z only, not already listed, max 50 total.
    /// @dev Permissionless by design (community track); the hard cap limits spam.
    function addTicker(string calldata ticker) external {
        _addTicker(ticker);
    }

    // ---------------------------------------------------------------------
    // Views
    // ---------------------------------------------------------------------

    function getTickers() external view returns (string[] memory) {
        return _tickers;
    }

    function tickerCount() external view returns (uint256) {
        return _tickers.length;
    }

    function isListed(string calldata ticker) external view returns (bool) {
        return _listed[keccak256(bytes(ticker))];
    }

    function getTally(string calldata ticker) external view returns (uint256 bulls, uint256 bears) {
        bytes32 h = keccak256(bytes(ticker));
        if (!_listed[h]) revert TickerNotListed(ticker);
        return (_bulls[h], _bears[h]);
    }

    /// @notice Most recent takes, newest first. n is capped at MAX_RECENT_TAKES and at takesCount().
    function getRecentTakes(uint256 n) external view returns (Take[] memory out) {
        uint256 len = _takes.length;
        uint256 count = n;
        if (count > MAX_RECENT_TAKES) count = MAX_RECENT_TAKES;
        if (count > len) count = len;

        out = new Take[](count);
        for (uint256 i = 0; i < count; i++) {
            Take storage t = _takes[len - 1 - i];
            out[i] = Take({voter: t.voter, ticker: t.ticker, bull: t.bull, note: t.note, timestamp: t.timestamp});
        }
    }

    function takesCount() external view returns (uint256) {
        return _takes.length;
    }

    /// @notice True if `voter` can vote on `ticker` right now (ticker listed and not yet voted today).
    function canVote(address voter, string calldata ticker) external view returns (bool) {
        bytes32 h = keccak256(bytes(ticker));
        if (!_listed[h]) return false;
        return _lastVoteDayPlusOne[voter][h] != _today() + 1;
    }

    /// @notice Live streak: returns 0 if the voter's last vote was before yesterday (UTC).
    function currentStreak(address voter) external view returns (uint256) {
        uint256 lastP1 = _lastActiveDayPlusOne[voter];
        if (lastP1 == 0) return 0;
        uint256 todayP1 = _today() + 1;
        if (lastP1 == todayP1 || lastP1 + 1 == todayP1) return streak[voter];
        return 0;
    }

    /// @notice Current UTC day index (days since Unix epoch).
    function currentDay() external view returns (uint256) {
        return _today();
    }

    // ---------------------------------------------------------------------
    // Internal
    // ---------------------------------------------------------------------

    function _today() internal view returns (uint256) {
        return block.timestamp / 1 days;
    }

    function _addTicker(string memory ticker) internal {
        bytes memory b = bytes(ticker);
        if (!_isValidTicker(b)) revert InvalidTicker(ticker);
        bytes32 h = keccak256(b);
        if (_listed[h]) revert TickerAlreadyListed(ticker);
        if (_tickers.length >= MAX_TICKERS) revert TooManyTickers();

        _listed[h] = true;
        _tickers.push(ticker);
        emit TickerAdded(ticker);
    }

    function _isValidTicker(bytes memory b) internal pure returns (bool) {
        uint256 len = b.length;
        if (len == 0 || len > MAX_TICKER_LENGTH) return false;
        for (uint256 i = 0; i < len; i++) {
            bytes1 c = b[i];
            if (c < 0x41 || c > 0x5A) return false; // 'A'..'Z'
        }
        return true;
    }
}
