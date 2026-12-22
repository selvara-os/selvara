// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtQuick.Dialogs

// Export: an image to another format, a PDF with its changes to a copy.
FileDialog {
    fileMode: FileDialog.SaveFile
    nameFilters: preview.exportFormats.map(function(format) { return format.toUpperCase() + " (*." + format + ")"; })
    defaultSuffix: preview.exportFormats.length > 0 ? preview.exportFormats[0] : ""
    onAccepted: {
        const name = selectedFile.toString();
        let format = name.substring(name.lastIndexOf(".") + 1).toLowerCase();
        if (preview.exportFormats.indexOf(format) < 0) {
            format = selectedNameFilter.extensions.length > 0 ? selectedNameFilter.extensions[0] : preview.exportFormats[0];
        }
        preview.exportAs(selectedFile, format);
    }
}
