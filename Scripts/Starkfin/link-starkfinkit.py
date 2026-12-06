#!/usr/bin/env python3
"""Links the local StarkfinKit package into the 'Swiftfin tvOS' target. Idempotent."""
import sys

PATH = "Swiftfin.xcodeproj/project.pbxproj"
BUILD_FILE = "5F4B1A000000000000000001"
PRODUCT_DEP = "5F4B1A000000000000000002"
PACKAGE_REF = "5F4B1A000000000000000003"

with open(PATH, encoding="utf-8") as f:
    text = f.read()

if PACKAGE_REF in text:
    print("already linked")
    sys.exit(0)

def insert_after(anchor: str, addition: str) -> None:
    global text
    count = text.count(anchor)
    assert count == 1, f"anchor found {count} times: {anchor!r}"
    text = text.replace(anchor, anchor + addition)

def insert_before(anchor: str, addition: str) -> None:
    global text
    count = text.count(anchor)
    assert count == 1, f"anchor found {count} times: {anchor!r}"
    text = text.replace(anchor, addition + anchor)

# 1. PBXBuildFile (next to tvOS PreferencesView build file)
insert_after(
    "\t\tE1A7B1652B9A9F7800152546 /* PreferencesView in Frameworks */ = {isa = PBXBuildFile; productRef = E1A7B1642B9A9F7800152546 /* PreferencesView */; };\n",
    f"\t\t{BUILD_FILE} /* StarkfinKit in Frameworks */ = {{isa = PBXBuildFile; productRef = {PRODUCT_DEP} /* StarkfinKit */; }};\n",
)
# 2. tvOS Frameworks build phase
insert_after(
    "\t\t\t\tE1A7B1652B9A9F7800152546 /* PreferencesView in Frameworks */,\n",
    f"\t\t\t\t{BUILD_FILE} /* StarkfinKit in Frameworks */,\n",
)
# 3. tvOS target packageProductDependencies
insert_after(
    "\t\t\t\tE1A7B1642B9A9F7800152546 /* PreferencesView */,\n",
    f"\t\t\t\t{PRODUCT_DEP} /* StarkfinKit */,\n",
)
# 4. Project packageReferences
insert_after(
    "\t\t\t\tE15D4F032B1B0C3C00442DB8 /* XCLocalSwiftPackageReference \"PreferencesView\" */,\n",
    f"\t\t\t\t{PACKAGE_REF} /* XCLocalSwiftPackageReference \"StarkfinKit\" */,\n",
)
# 5. XCLocalSwiftPackageReference section
insert_before(
    "/* End XCLocalSwiftPackageReference section */",
    f"\t\t{PACKAGE_REF} /* XCLocalSwiftPackageReference \"StarkfinKit\" */ = {{\n"
    "\t\t\tisa = XCLocalSwiftPackageReference;\n"
    "\t\t\trelativePath = StarkfinKit;\n"
    "\t\t};\n",
)
# 6. XCSwiftPackageProductDependency section
insert_before(
    "/* End XCSwiftPackageProductDependency section */",
    f"\t\t{PRODUCT_DEP} /* StarkfinKit */ = {{\n"
    "\t\t\tisa = XCSwiftPackageProductDependency;\n"
    f"\t\t\tpackage = {PACKAGE_REF} /* XCLocalSwiftPackageReference \"StarkfinKit\" */;\n"
    "\t\t\tproductName = StarkfinKit;\n"
    "\t\t};\n",
)

with open(PATH, "w", encoding="utf-8") as f:
    f.write(text)
print("linked StarkfinKit into Swiftfin tvOS")
