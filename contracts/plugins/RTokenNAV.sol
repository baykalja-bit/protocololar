// SPDX-License-Identifier: BlueOak-1.0.0
pragma solidity 0.8.28;

import "../interfaces/IMain.sol";
import "../interfaces/IBackingManager.sol";
import "../interfaces/IBasketHandler.sol";
import "../interfaces/IAsset.sol";
import "../interfaces/IAssetRegistry.sol";
import "../libraries/Fixed.sol";

/// @title RTokenNAV
/// @notice Read-only, oracle-marked NAV for the current basket backing an RToken.
/// @dev Values only assets that have a non-zero current basket quantity. Balances include
///      tokens held by the BackingManager and sell amounts currently out in Reserve trades,
///      as reported by BackingManager.tradingContext(). This is a reporting lens, not a
///      replacement for Reserve basket-unit, issuance, or redemption accounting.
contract RTokenNAV {
    using FixLib for uint192;

    error MainIsZero();
    error ZeroSupply();

    IMain public immutable main;

    constructor(IMain main_) {
        if (address(main_) == address(0)) revert MainIsZero();
        main = main_;
    }

    /// @notice Return NAV per RToken and aggregate marked value of current basket assets.
    /// @return navLow Conservative NAV per RToken using each asset's low oracle price
    /// @return navHigh Upper NAV per RToken using each asset's high oracle price; FIX_MAX
    ///         indicates at least one held basket asset has an unbounded/unpriced high value
    /// @return totalValueLow Aggregate low marked value in the protocol unit of account
    /// @return totalValueHigh Aggregate high marked value; FIX_MAX has the same sentinel meaning
    function nav()
        external
        view
        returns (
            uint192 navLow,
            uint192 navHigh,
            uint192 totalValueLow,
            uint192 totalValueHigh
        )
    {
        IBackingManager backingManager = main.backingManager();
        IBasketHandler basketHandler = main.basketHandler();

        (TradingContext memory ctx, Registry memory reg) = backingManager.tradingContext(
            basketHandler.basketsHeldBy(address(backingManager))
        );

        uint256 len = reg.assets.length;
        for (uint256 i = 0; i < len; ++i) {
            // Exclude registered assets that are not in the active reference basket.
            if (ctx.quantities[i] == 0 || ctx.bals[i] == 0) continue;

            (uint192 low, uint192 high) = reg.assets[i].price();
            totalValueLow += ctx.bals[i].mul(low);

            // Asset.price() uses FIX_MAX as the high-price sentinel when no finite upper
            // bound is available. Preserve that sentinel instead of overflowing on multiply.
            if (high == FIX_MAX) {
                totalValueHigh = FIX_MAX;
            } else if (totalValueHigh != FIX_MAX) {
                totalValueHigh += ctx.bals[i].mul(high);
            }
        }

        uint256 supply = main.rToken().totalSupply();
        if (supply == 0) revert ZeroSupply();

        // RToken uses 18 decimals. Convert raw ERC20 supply to 18-decimal fixed point.
        uint192 supplyFix = shiftl_toFix(supply, -18);
        navLow = totalValueLow.div(supplyFix);

        if (totalValueHigh == FIX_MAX) {
            navHigh = FIX_MAX;
        } else {
            navHigh = totalValueHigh.div(supplyFix);
        }
    }
}
