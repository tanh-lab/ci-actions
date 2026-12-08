#!/usr/bin/env python3
"""Decide the result of an aggregate ("result") job.

Passes when every needed job succeeded. Otherwise it fails, with one exception: jobs that
never started because no hosted runner picked them up may be tolerated.

Such a job is recognised by all of:
  - conclusion "cancelled", no steps and no runner (it never ran a line),
  - a runner label matching TOLERATE_UNSTARTED_LABELS (for example "macos"),
  - the annotation GitHub puts on it: "The job was not acquired by Runner ...",
  - the run itself was not cancelled (a newer push, a removal from the merge queue).

Every other job of the run attempt must have succeeded or been skipped. An error while
asking the API is a failure: nothing is tolerated on a guess. A transient one (a 5xx, a
429, no HTTP response at all) is retried first, a few times with a growing pause.

Environment: NEEDS (toJSON(needs)), TOLERATE_UNSTARTED_LABELS (regex, empty = strict),
IGNORE_JOBS (regex of job names left out), RUN_CANCELLED ("true"/"false"),
GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT, GH_TOKEN (for `gh api`).
"""

import json
import os
import re
import subprocess
import sys
import time

NOT_ACQUIRED = re.compile(r"not acquired by Runner", re.IGNORECASE)


HTTP_STATUS = re.compile(r"HTTP (\d{3})")
# Pauses before each retry of a transient API error (seconds): five tries in ~30 s.
RETRY_PAUSES = (2, 4, 8, 16)


def transient(stderr):
    """A 5xx, a 429, or no HTTP status at all (a dropped connection, a timeout)."""
    match = HTTP_STATUS.search(stderr)
    if not match:
        return True
    status = int(match.group(1))
    return status >= 500 or status == 429


def api(path, pauses=RETRY_PAUSES, sleep=time.sleep):
    """`gh api --paginate path`'s output. Retries a transient error (see transient());
    any other error, or a transient one that outlasts the retries, raises."""
    for pause in (*pauses, None):
        out = subprocess.run(["gh", "api", "--paginate", path], capture_output=True, text=True)
        if out.returncode == 0:
            return out.stdout
        error = out.stderr.strip()
        if pause is None or not transient(error):
            raise RuntimeError(f"gh api {path}: {error}")
        print(f"::notice::gh api {path} failed ({error}), retrying in {pause} s")
        sleep(pause)
    raise AssertionError("unreachable")


def fail(message):
    print(f"::error::{message}")
    sys.exit(1)


def main():
    needs = json.loads(os.environ.get("NEEDS") or "{}")
    results = {name: need.get("result") for name, need in needs.items()}
    for name, result in results.items():
        print(f"{name}: {result}")
    if not results:
        fail("no needed jobs: pass NEEDS: ${{ toJSON(needs) }}")
    if all(result == "success" for result in results.values()):
        print("every needed job succeeded")
        return

    if os.environ.get("RUN_CANCELLED") == "true":
        fail("the run was cancelled")
    if any(result == "skipped" for result in results.values()):
        fail("a needed job was skipped")
    pattern = os.environ.get("TOLERATE_UNSTARTED_LABELS") or ""
    if not pattern:
        fail("a needed job did not succeed")
    labels_re = re.compile(pattern, re.IGNORECASE)
    ignore = os.environ.get("IGNORE_JOBS") or ""
    ignore_re = re.compile(ignore) if ignore else None

    repo = os.environ["GITHUB_REPOSITORY"]
    run = os.environ["GITHUB_RUN_ID"]
    attempt = os.environ.get("GITHUB_RUN_ATTEMPT") or "1"
    try:
        pages = api(f"repos/{repo}/actions/runs/{run}/attempts/{attempt}/jobs?per_page=100")
        jobs = []
        # --paginate prints one JSON document per page.
        decoder = json.JSONDecoder()
        position = 0
        while position < len(pages):
            document, position = decoder.raw_decode(pages, position)
            jobs += document["jobs"]
            while position < len(pages) and pages[position].isspace():
                position += 1
    except (RuntimeError, ValueError, KeyError) as error:
        fail(f"could not list the jobs of this run, so nothing is tolerated: {error}")

    tolerated = []
    for job in jobs:
        name = job["name"]
        conclusion = job.get("conclusion")
        if ignore_re and ignore_re.search(name):
            continue
        if conclusion in (None, "success", "skipped"):
            continue  # None: still running (this job itself)
        unstarted = (
            conclusion == "cancelled" and not job.get("steps") and not job.get("runner_id")
        )
        labels = ",".join(job.get("labels") or [])
        if not (unstarted and labels_re.search(labels)):
            fail(f"'{name}' ended as {conclusion}")
        try:
            annotations = json.loads(api(f"repos/{repo}/check-runs/{job['id']}/annotations"))
        except (RuntimeError, ValueError) as error:
            fail(f"'{name}' never started, but its annotations could not be read: {error}")
        if not any(NOT_ACQUIRED.search(a.get("message") or "") for a in annotations):
            fail(f"'{name}' was cancelled before it started, and not for a missing runner")
        tolerated.append(f"{name} ({labels})")

    if not tolerated:
        fail("a needed job did not succeed, and no job of the run explains it")
    for name in tolerated:
        print(f"::warning::{name} never got a hosted runner and did not run. Tolerated.")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as out:
            out.write("### Jobs that did not run\n\nGitHub had no runner for:\n\n")
            out.writelines(f"- {name}\n" for name in tolerated)
            out.write("\nEvery job that did run succeeded, so this check passes.\n")
    print("passing: every job that ran succeeded")


if __name__ == "__main__":
    main()
