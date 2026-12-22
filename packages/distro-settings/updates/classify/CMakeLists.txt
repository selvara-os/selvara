# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later

# The update categorization rules (docs/update-classification.md): a small
# static library with no D-Bus, PackageKit or UI, for Software Update.
add_library(updateclassify STATIC updateclassifier.cpp)
target_include_directories(updateclassify PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
target_link_libraries(updateclassify PUBLIC Qt6::Core)
set_target_properties(updateclassify PROPERTIES POSITION_INDEPENDENT_CODE ON)

if(BUILD_TESTING)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    include(ECMAddTests)
    ecm_add_test(autotests/updateclassifiertest.cpp
        TEST_NAME updates-classify
        LINK_LIBRARIES Qt6::Test Qt6::Core updateclassify)
    target_compile_definitions(updates-classify PRIVATE
        FIXTURE_DIR="${CMAKE_CURRENT_SOURCE_DIR}/autotests/fixtures"
        HELD_STACK_LIST="${CMAKE_CURRENT_SOURCE_DIR}/autotests/fixtures/held-stack.list")
endif()
