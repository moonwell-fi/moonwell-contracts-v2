//SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity 0.8.19;

import {AllChainAddresses as Addresses} from "@proposals/Addresses.sol";
import {ActionType} from "@proposals/proposalTypes/IProposal.sol";
import {MarketUpdateV2Template} from "@proposals/templates/MarketUpdateV2.sol";
import {BASE_FORK_ID} from "@utils/ChainIds.sol";
import {MToken} from "@protocol/MToken.sol";

interface IOwnable {
    function owner() external view returns (address);
}

/// @title MIP-X80: Anthias Labs Risk Parameter Recommendations (12/7/26)
/// @notice all market updates come from x80.json via the template: AERO CF on
/// Base, OP and rETH CFs on OP Mainnet, and Base WETH moving to the existing
/// flat 1% model JUMP_RATE_IRM_BASE_FLAT_MIP_X55 (also used by cbETH).
///
/// The template sends _setInterestRateModel to the market itself, but the
/// WETH market's admin is MWETH_OWNER_WRAPPER: called directly by the
/// Temporal Governor it returns UNAUTHORIZED silently instead of reverting.
/// build() retargets that one action to the wrapper's owner-gated
/// passthrough with identical calldata. The template's validate() then checks
/// the market's model against the JSON as usual.
/// forge script proposals/mips/mip-x80/mip-x80.sol:mipx80 --ffi -vvv
contract mipx80 is MarketUpdateV2Template {
    string public constant WETH_MARKET = "MOONWELL_WETH";
    string public constant WETH_WRAPPER = "MWETH_OWNER_WRAPPER";

    function name() external pure override returns (string memory) {
        return "MIP-X80";
    }

    /// @notice pre-state asserts live here, not in build(), so a harness that
    /// builds twice on one fork does not trip them
    function afterDeploy(Addresses addresses, address) public override {
        vm.selectFork(BASE_FORK_ID);

        address wrapper = addresses.getAddress(WETH_WRAPPER);
        assertEq(
            MToken(addresses.getAddress(WETH_MARKET)).admin(),
            wrapper,
            "MIP-X80: WETH market admin is not MWETH_OWNER_WRAPPER"
        );
        assertEq(
            IOwnable(wrapper).owner(),
            addresses.getAddress("TEMPORAL_GOVERNOR"),
            "MIP-X80: MWETH_OWNER_WRAPPER owner is not TEMPORAL_GOVERNOR"
        );

        vm.selectFork(primaryForkId());
    }

    function build(Addresses addresses) public override {
        super.build(addresses);

        vm.selectFork(BASE_FORK_ID);

        address market = addresses.getAddress(WETH_MARKET);
        address wrapper = addresses.getAddress(WETH_WRAPPER);

        uint256 retargeted;
        for (uint256 i = 0; i < actions.length; i++) {
            if (
                actions[i].actionType != ActionType.Base ||
                actions[i].target != market
            ) {
                continue;
            }

            bytes memory data = actions[i].data;
            require(
                bytes4(data) == MToken._setInterestRateModel.selector,
                "MIP-X80: unexpected admin action on WETH market"
            );

            actions[i].target = wrapper;
            actions[i].description = string.concat(
                actions[i].description,
                " via MWETH_OWNER_WRAPPER"
            );
            retargeted++;
        }

        require(
            retargeted == 1,
            "MIP-X80: expected one WETH IRM action to retarget"
        );

        vm.selectFork(primaryForkId());
    }
}
