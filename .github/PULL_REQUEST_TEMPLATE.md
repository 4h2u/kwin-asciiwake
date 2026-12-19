## Summary

Describe the user-visible change and its scope.


## Validation

- [ ] Relevant JavaScript and Python suites pass.
- [ ] `tests/test_common.sh` and `bash -n` pass for touched shell scripts.
- [ ] QML smoke/`qmllint` and `py_compile` pass where applicable.
- [ ] Both QSBs were rebuilt after shader edits and have matching hashes.
- [ ] `git diff --check` passes.
- [ ] Documentation and configuration compatibility were updated where needed.

## Safety and performance

- [ ] No files are installed into `/usr`, `/usr/local`, or the greeter.
- [ ] Tests did not modify live user configuration or caches.
- [ ] No native scene graph, glyph quads, prepass, assembly, or Canvas `ImageData` path was added.
- [ ] Numeric/reference tests cover behavior changes; measured and inferred results are distinguished.

## Remaining risks

List visual/GPU checks, unsupported environments, and deferred work.

