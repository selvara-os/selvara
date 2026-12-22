// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

// Fail closed: future or unknown security modes must never be treated as open.
function authenticationKind(securityType, enums) {
    if (!enums || typeof securityType !== "number")
        return "unsupported";

    if (securityType === enums.NoneSecurity)
        return "open";

    if (securityType === enums.OWE)
        return "enhanced-open";

    if (securityType === enums.StaticWep
            || securityType === enums.WpaPsk
            || securityType === enums.Wpa2Psk
            || securityType === enums.SAE)
        return "personal";

    if (securityType === enums.DynamicWep
            || securityType === enums.Leap
            || securityType === enums.WpaEap
            || securityType === enums.Wpa2Eap
            || securityType === enums.Wpa3SuiteB192)
        return "enterprise";

    return "unsupported";
}

// New saved profiles must go through the NetworkManager editor, which owns
// secret handling. This page never collects or forwards a password.
function requiresProfileEditor(kind) {
    return kind !== "open" && kind !== "enhanced-open";
}
