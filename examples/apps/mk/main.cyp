# A build tool like make: runs the tasks of a build file, in parallel, and only those whose inputs have changed.
#
#   main.cyp [-f FILE] [-j N] [-k] [--plan] [NAME=VALUE ...] [TARGET ...]
import argparse
import os
import sys
import tempfile
from mk.cache import Cache
from mk.errors import BuildError
from mk.graph import Graph
from mk.parser import parse
from mk.runner import Outcome, Report, Runner

def show(report):
    match report.outcome:
        case Made(output): print(f"  made     {report.name}" + ("\n" + "".join(f"           | {l}\n" for l in output.splitlines())).rstrip())
        case Fresh: print(f"  fresh    {report.name}")
        case Failed(why, output): print(f"  FAILED   {report.name}: {why}" + ("\n" + output).rstrip())
        case Skipped(because): print(f"  skipped  {report.name}: {because}")

def main():
    p = argparse.ArgumentParser("mk", "Runs the tasks of a build file.")
    file = p.add_argument("--file", "-f", default="build.mk", help="the build file")
    jobs = p.add_argument("--jobs", "-j", type=int, default=4, help="number of threads")
    keep = p.add_flag("--keep-going", "-k", help="run what does not depend on a failed task")
    plan = p.add_flag("--plan", help="only show what could run at the same time")
    words = p.add_list("words", help="targets, or NAME=VALUE to set a variable")
    p.parse_args()

    settings = {}
    goals = []
    for w in words.value:
        name, eq, value = w.partition("=")
        if eq: settings[name] = value
        else: goals.append(w)
    try:
        with open(file.value) as f: tasks = parse(f.read(), file.value, settings)
        if not tasks: raise BuildError(f"{file.value} has no tasks")
        folder = os.path.dirname(file.value)
        if folder: os.chdir(folder)
        graph = Graph(tasks)
        if not goals: goals = [tasks[0].name]
        if plan.value:
            for i, names in enumerate(graph.levels(goals), 1): print(f"{i}. {', '.join(names)}")
            return
        cache = Cache(".mk-cache.json")
        try: summary = Runner(graph, cache, jobs.value, keep.value, show).run(goals)
        finally: cache.save()
        print(f"{summary.count('made')} made, {summary.count('fresh')} fresh" + ("" if summary.ok else ", with errors"))
        if not summary.ok: sys.exit(1)
    except (BuildError, OSError) as e:
        sys.exit(f"mk: {e}")
