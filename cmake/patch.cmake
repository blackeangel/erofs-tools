function(patch_file target_file patch_file)
    execute_process(COMMAND readlink -f ${target_file} OUTPUT_VARIABLE PATH_TARGET_FILE)
    string(REGEX REPLACE "\n$" "" PATH_TARGET_FILE "${PATH_TARGET_FILE}")
    execute_process(COMMAND patch -u -N -s --no-backup-if-mismatch -r "/dev/null"
        "${PATH_TARGET_FILE}"
        "${patch_file}"
    )
endfunction(patch_file)

function(patch_files target_dir patch_file)
    execute_process(COMMAND readlink -f ${target_dir} OUTPUT_VARIABLE PATH_TARGET_DIR)
    string(REGEX REPLACE "\n$" "" PATH_TARGET_DIR "${PATH_TARGET_DIR}")
    execute_process(COMMAND patch -u -N -s --no-backup-if-mismatch -r "/dev/null"
        WORKING_DIRECTORY "${PATH_TARGET_DIR}"
        INPUT_FILE "${patch_file}"
    )
endfunction(patch_files)

# Apply a git-style (-p1) patch that spans several directories of the source tree.
function(patch_tree_p1 target_dir patch_file)
    execute_process(COMMAND readlink -f ${target_dir} OUTPUT_VARIABLE PATH_TARGET_DIR)
    string(REGEX REPLACE "\n$" "" PATH_TARGET_DIR "${PATH_TARGET_DIR}")
    execute_process(COMMAND patch -p1 -u -N -s --no-backup-if-mismatch -r "/dev/null"
        WORKING_DIRECTORY "${PATH_TARGET_DIR}"
        INPUT_FILE "${patch_file}"
    )
endfunction(patch_tree_p1)
