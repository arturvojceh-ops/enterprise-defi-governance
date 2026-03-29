// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../contracts/EnterpriseGovernance.sol";
import "../contracts/EnterpriseToken.sol";
import "../contracts/EnterpriseMultiSig.sol";
import "@openzeppelin/contracts/governance/TimelockController.sol";

contract Deploy is Script {
    EnterpriseToken public token;
    EnterpriseGovernance public governance;
    EnterpriseMultiSig public multiSig;
    TimelockController public timelock;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // Deploy token
        token = new EnterpriseToken();
        
        // Deploy timelock controller
        address[] memory proposers = new address[](1);
        proposers[0] = deployer;
        
        address[] memory executors = new address[](1);
        executors[0] = deployer;
        
        timelock = new TimelockController(
            2 days, // minDelay
            proposers,
            executors,
            deployer // admin
        );
        
        // Deploy governance
        governance = new EnterpriseGovernance(
            address(token),
            timelock
        );
        
        // Deploy multi-sig
        multiSig = new EnterpriseMultiSig();
        
        // Setup roles
        token.grantRole(token.MINTER_ROLE(), address(governance));
        token.grantRole(token.BURNER_ROLE(), address(governance));
        
        timelock.grantRole(timelock.PROPOSER_ROLE(), address(governance));
        timelock.grantRole(timelock.EXECUTOR_ROLE(), address(governance));
        timelock.grantRole(timelock.CANCELLER_ROLE(), address(governance));
        
        // Transfer ownership
        timelock.renounceRole(timelock.TIMELOCK_ADMIN_ROLE(), deployer);
        governance.renounceRole(governance.DEFAULT_ADMIN_ROLE(), deployer);
        
        vm.stopBroadcast();
        
        console.log("EnterpriseToken deployed at:", address(token));
        console.log("EnterpriseGovernance deployed at:", address(governance));
        console.log("EnterpriseMultiSig deployed at:", address(multiSig));
        console.log("TimelockController deployed at:", address(timelock));
    }
}
