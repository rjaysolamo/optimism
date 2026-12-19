// SPDX-License-Identifier: MIT
pragma solidity 0.8.15;

import { Test } from "test/setup/Test.sol";

import { AddressAliasHelper } from "src/vendor/AddressAliasHelper.sol";
import { BridgeHookDecoder } from "src/libraries/BridgeHookDecoder.sol";
import { BridgeHookTypes } from "src/libraries/BridgeHookTypes.sol";
import { Predeploys } from "src/libraries/Predeploys.sol";

import { ICrossDomainMessenger } from "interfaces/universal/ICrossDomainMessenger.sol";
import { IStandardBridge } from "interfaces/universal/IStandardBridge.sol";

/// @notice Reference decoder using Solidity's canonical ABI decoder.
contract BridgeHookDecoderMalformedExtraDataHarness {
    function decodeFinalizeBridgeERC20(bytes calldata data) external pure {
        abi.decode(data[4:], (address, address, address, address, uint256, bytes));
    }
}

/// @notice Checks whether the bridge-hook recognizer accepts a bridge call whose dynamic
///         extraData offset is malformed, even though Solidity's ABI decoder rejects it.
contract BridgeHookDecoderMalformedExtraData_Test is Test {
    address internal constant L1_MESSENGER = 0x1111111111111111111111111111111111111111;
    address internal constant L1_BRIDGE = 0x2222222222222222222222222222222222222222;

    function test_recognizeTokenTransfer_malformedBridgeExtraData_isRecognized() external {
        BridgeHookDecoderMalformedExtraDataHarness harness = new BridgeHookDecoderMalformedExtraDataHarness();

        // The six-word head is present, but the dynamic bytes offset points outside the call data.
        bytes memory malformedBridgeCall = bytes.concat(
            IStandardBridge.finalizeBridgeERC20.selector,
            abi.encode(address(1), address(2), address(3), address(4), uint256(5), type(uint256).max)
        );

        (bool canonicalDecodeSucceeded,) = address(harness).staticcall(
            abi.encodeCall(BridgeHookDecoderMalformedExtraDataHarness.decodeFinalizeBridgeERC20, (malformedBridgeCall))
        );
        assertFalse(canonicalDecodeSucceeded, "canonical ABI decoding must reject the invalid offset");

        bytes memory relayCall = abi.encodeCall(
            ICrossDomainMessenger.relayMessage,
            (uint256(0), L1_BRIDGE, Predeploys.L2_STANDARD_BRIDGE, uint256(0), uint256(0), malformedBridgeCall)
        );

        BridgeHookTypes.Item memory item;
        item.direction = BridgeHookTypes.Direction.Deposit;
        item.aliased = true;
        item.from = AddressAliasHelper.applyL1ToL2Alias(L1_MESSENGER);
        item.to = Predeploys.L2_CROSS_DOMAIN_MESSENGER;
        item.data = abi.encodeCall(
            ICrossDomainMessenger.relayMessage,
            (uint256(0), L1_BRIDGE, Predeploys.L2_STANDARD_BRIDGE, uint256(0), uint256(0), malformedBridgeCall)
        );

        (bool recognized, bytes memory recognizedMessage) =
            BridgeHookDecoder.recognizeTokenTransfer(item, L1_MESSENGER, L1_BRIDGE);

        assertTrue(recognized, "recognizer currently classifies the malformed bridge call as a token transfer");
        assertEq(recognizedMessage, malformedBridgeCall);
    }
}
