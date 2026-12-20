#pragma once
#include <string>
#include "ast.hpp"

// Generates QBE IR for a type-checked program. When optimize is true the
// MIR passes run (inlining, strength reduction, const-fold + DCE).
// `target` selects platform ABI constants (e.g. amd64_apple vs amd64_sysv);
// empty uses the host platform.
std::string genQBE(Program& prog, bool optimize, const std::string& target = "");
