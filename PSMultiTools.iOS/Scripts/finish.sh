#!/bin/sh
# Copies the files of prepare.sh into the finished app and gives it the version number from Directory.Build.props.
set -e
ditto "$DERIVED_FILE_DIR/Resources" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
VERSION=$(sed -n 's:.*<Version>\([0-9.]*\)</Version>.*:\1:p' "$SRCROOT/../Directory.Build.props")
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" "$TARGET_BUILD_DIR/$INFOPLIST_PATH"
