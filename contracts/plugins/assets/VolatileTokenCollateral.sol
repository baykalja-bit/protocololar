// SPDX-License-Identifier: BlueOak-1.0.0
pragma solidity 0.8.28;

import "@chainlink/contracts/src/v0.8/interfaces/AggregatorV3Interface.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import "../../interfaces/IAsset.sol";
import "../../libraries/Fixed.sol";
import "./Asset.sol";
import "./OracleLib.sol";

/// @notice Configuration for a directly-priced, volatile ERC20 collateral.
struct VolatileCollateralConfig {
    uint48 priceTimeout; // Seconds over which saved prices decay
    AggregatorV3Interface chainlinkFeed; // Feed units: UoA/token
    uint192 oracleError; // Maximum tolerated oracle error fraction
    IERC20Metadata erc20;
    uint192 maxTradeVolume; // UoA
    uint48 oracleTimeout; // Maximum feed age
    bytes32 targetName_; // Token reference unit name, e.g. WETH
    uint48 delayUntilDefault; // Grace period for an unavailable/invalid feed
}

/// @title VolatileTokenCollateral
/// @notice Collateral plugin for a volatile ERC20 with a direct UoA/token oracle feed.
/// @dev Unlike FiatCollateral, this plugin does not assume the token is pegged to a target.
///      Price movements alone do not trigger default. A zero price or unavailable/stale
///      oracle makes the collateral IFFY, then DISABLED after delayUntilDefault.
///      The inherited Asset price-decay logic remains responsible for conservative pricing.
contract VolatileTokenCollateral is ICollateral, Asset {
    using FixLib for uint192;
    using OracleLib for AggregatorV3Interface;

    uint48 private constant NEVER = type(uint48).max;
    uint48 private _whenDefault = NEVER;

    bytes32 public immutable override targetName;
    uint48 public immutable delayUntilDefault;

    uint192 public constant override savedPegPrice = FIX_ONE;

    constructor(VolatileCollateralConfig memory config)
        Asset(
            config.priceTimeout,
            config.chainlinkFeed,
            config.oracleError,
            config.erc20,
            config.maxTradeVolume,
            config.oracleTimeout
        )
    {
        require(config.targetName_ != bytes32(0), "targetName missing");
        require(config.delayUntilDefault != 0, "delayUntilDefault zero");
        require(config.delayUntilDefault <= 1209600, "delayUntilDefault too long");
        targetName = config.targetName_;
        delayUntilDefault = config.delayUntilDefault;
    }

    /// @notice Return direct UoA/token pricing and the token's self-referential target rate.
    function tryPrice()
        external
        view
        override
        returns (uint192 low, uint192 high, uint192 pegPrice)
    {
        uint192 p = chainlinkFeed.price(oracleTimeout);
        uint192 err = p.mul(oracleError, CEIL);
        low = p - err;
        high = p + err;
        pegPrice = FIX_ONE;
    }

    /// @notice Refresh oracle price and collateral status.
    /// @dev Does not mark a volatile token default merely because its market price fell.
    function refresh() public override(Asset, IAsset) {
        CollateralStatus oldStatus = status();

        try this.tryPrice() returns (uint192 low, uint192 high, uint192) {
            if (high != FIX_MAX) {
                savedLowPrice = low;
                savedHighPrice = high;
                lastSave = uint48(block.timestamp);
            } else {
                assert(low == 0);
            }

            if (low == 0) {
                markStatus(CollateralStatus.IFFY);
            } else {
                markStatus(CollateralStatus.SOUND);
            }
        } catch (bytes memory errData) {
            // Preserve the protocol convention: empty revert data is an unexpected failure.
            if (errData.length == 0) revert();
            markStatus(CollateralStatus.IFFY);
        }

        CollateralStatus newStatus = status();
        if (oldStatus != newStatus) {
            emit CollateralStatusChanged(oldStatus, newStatus);
        }
    }

    function status() public view override returns (CollateralStatus) {
        if (_whenDefault == NEVER) return CollateralStatus.SOUND;
        if (_whenDefault > block.timestamp) return CollateralStatus.IFFY;
        return CollateralStatus.DISABLED;
    }

    function markStatus(CollateralStatus status_) internal {
        if (_whenDefault <= block.timestamp) return;

        if (status_ == CollateralStatus.SOUND) {
            _whenDefault = NEVER;
        } else if (status_ == CollateralStatus.IFFY) {
            uint256 defaultAt = block.timestamp + uint256(delayUntilDefault);
            if (defaultAt < NEVER && defaultAt < _whenDefault) {
                _whenDefault = uint48(defaultAt);
            }
        } else if (status_ == CollateralStatus.DISABLED) {
            _whenDefault = uint48(block.timestamp);
        }
    }

    function whenDefault() external view returns (uint256) {
        return _whenDefault;
    }

    /// @dev Directly held ERC20: one reference unit per token.
    function refPerTok() public pure override returns (uint192) {
        return FIX_ONE;
    }

    /// @dev The reference unit is the token itself, as in SelfReferentialCollateral.
    function targetPerRef() public pure override returns (uint192) {
        return FIX_ONE;
    }

    function isCollateral() external pure override(Asset, IAsset) returns (bool) {
        return true;
    }
}
