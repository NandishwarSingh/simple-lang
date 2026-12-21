#pragma once
#include "ast.hpp"

// Type-checks the program and annotates every Expr with its type.
// `target` selects the target OS (empty = host), matching genQBE.
// Throws CompileError on the first problem found.
void analyze(Program& prog, const std::string& target = "");
