//
//  main.swift
//  automail
//
//  Created by Ky on 2026-12-08.
//

import Foundation

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif



// Automail ignores `SIGPIPE`, so that a tool of the system that ends before it reads its input causes an error, and does not stop Automail.
signal(SIGPIPE, SIG_IGN)

exit(await AutomailProgram.run(arguments: CommandLine.arguments).rawValue)
