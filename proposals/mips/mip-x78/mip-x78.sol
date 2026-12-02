//SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity 0.8.19;

import {ActionType} from "@proposals/proposalTypes/IProposal.sol";
import {AllChainAddresses as Addresses} from "@proposals/Addresses.sol";
import {BASE_FORK_ID, BASE_CHAIN_ID} from "@utils/ChainIds.sol";
import {MToken} from "@protocol/MToken.sol";
import {MErc20} from "@protocol/MErc20.sol";
import {ChainlinkOracle} from "@protocol/oracles/ChainlinkOracle.sol";
import {MarketUpdateV2Template} from "@proposals/templates/MarketUpdateV2.sol";
import {IERC20Metadata as IERC20} from "@openzeppelin-contracts/contracts/token/ERC20/extensions/IERC20Metadata.sol";

/// @title MIP-X78: Anthias Labs Risk Parameter Recommendations (11/29/26)
/// @notice x78.json market updates, plus a fixed price for WELL on Base
///         (Chainlink is deprecating the WELL / USD feed).
contract mipx78 is MarketUpdateV2Template {
    /// @notice ChainlinkOracle.getUnderlyingPrice(mWELL) at Base block
    ///         64,812,990 (1208300000000000); WELL has 18 decimals so the
    ///         mantissa is stored as returned, no rescaling
    uint256 public constant WELL_PRICE = 0.0012083e18;

    function name() external pure override returns (string memory) {
        return "MIP-X78";
    }

    function build(Addresses addresses) public override {
        super.build(addresses);

        vm.selectFork(BASE_FORK_ID);

        _pushAction(
            addresses.getAddress("CHAINLINK_ORACLE"),
            abi.encodeWithSignature(
                "setUnderlyingPrice(address,uint256)",
                addresses.getAddress("MOONWELL_WELL"),
                WELL_PRICE
            ),
            "Set fixed $0.0012083 price for WELL on Base",
            ActionType.Base
        );
    }

    function validate(Addresses addresses, address deployer) public override {
        super.validate(addresses, deployer);

        vm.selectFork(BASE_FORK_ID);

        address mWell = addresses.getAddress("MOONWELL_WELL");
        assertEq(
            IERC20(MErc20(mWell).underlying()).decimals(),
            18,
            "WELL decimals"
        );
        assertEq(
            ChainlinkOracle(addresses.getAddress("CHAINLINK_ORACLE"))
                .getUnderlyingPrice(MToken(mWell)),
            WELL_PRICE,
            "WELL price not fixed"
        );
    }

    function expectedPriceChanges(
        Addresses addresses
    ) public view override returns (address[] memory changes) {
        changes = new address[](1);
        changes[0] = addresses.getAddress("MOONWELL_WELL", BASE_CHAIN_ID);
    }
}
