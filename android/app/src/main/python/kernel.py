import ast
import base64
import contextlib
import io
import os
import sys
import threading
import traceback
import warnings

plt = None
_PANDAS_MISSING = object()
pd = None

_KERNELS = {}
_CWD_LOCK = threading.Lock()


def _configure_warnings():
    # Suppress third-party deprecation noise from bundled matplotlib/pyparsing
    # so notebook users see their actual cell outputs.
    warnings.filterwarnings(
        "ignore",
        message=r".*setParseAction.*deprecated.*",
        category=DeprecationWarning,
    )
    warnings.filterwarnings(
        "ignore",
        message=r".*parseString.*deprecated.*",
        category=DeprecationWarning,
    )
    warnings.filterwarnings(
        "ignore",
        message=r".*resetCache.*deprecated.*",
        category=DeprecationWarning,
    )
    warnings.filterwarnings(
        "ignore",
        message=r".*enablePackrat.*deprecated.*",
        category=DeprecationWarning,
    )


def create_kernel(kernel_id, project_dir):
    _configure_warnings()
    _KERNELS[kernel_id] = {
        "globals": {"__name__": "__main__"},
        "project_dir": project_dir,
        "plot_counter": 0,
    }
    _ensure_dirs(project_dir)
    return kernel_id


def restart_kernel(kernel_id, project_dir):
    _configure_warnings()
    _KERNELS[kernel_id] = {
        "globals": {"__name__": "__main__"},
        "project_dir": project_dir,
        "plot_counter": 0,
    }
    _ensure_dirs(project_dir)
    return kernel_id


def dispose_kernel(kernel_id):
    if kernel_id in _KERNELS:
        del _KERNELS[kernel_id]


def run_code(kernel_id, code, cell_id):
    kernel = _KERNELS.get(kernel_id)
    if kernel is None:
        raise RuntimeError("Kernel not initialized")

    project_dir = kernel["project_dir"]
    _ensure_dirs(project_dir)

    stdout_io = io.StringIO()
    stderr_io = io.StringIO()
    error = None
    result_repr = ""
    with _CWD_LOCK:
        old_cwd = os.getcwd()
        try:
            os.chdir(project_dir)
            with contextlib.redirect_stdout(stdout_io), contextlib.redirect_stderr(stderr_io):
                result = _exec_with_last_expr(code, kernel["globals"])
                result_repr = _format_repr(result)
        except Exception as exc:
            error = {
                "type": exc.__class__.__name__,
                "message": str(exc),
                "traceback": traceback.format_exc(),
            }
        finally:
            os.chdir(old_cwd)

    images = _capture_figures(kernel) if error is None else []

    if error is not None:
        result_repr = ""

    return {
        "stdout": stdout_io.getvalue(),
        "stderr": stderr_io.getvalue(),
        "error": error,
        "images": images,
        "repr": result_repr,
        "cellId": cell_id,
    }


def _exec_with_last_expr(code, globals_env):
    if not code.strip():
        return None
    globals_env["input"] = _unsupported_input
    tree = ast.parse(code, mode="exec")
    last_expr = None
    if tree.body and isinstance(tree.body[-1], ast.Expr):
        last_expr = tree.body.pop()
    exec(compile(tree, filename="<cell>", mode="exec"), globals_env)
    if last_expr is not None:
        return eval(compile(ast.Expression(last_expr.value), filename="<cell>", mode="eval"), globals_env)
    return None


def _format_repr(value):
    if value is None:
        return ""
    pandas = _get_pandas()
    if pandas is not None and hasattr(pandas, "DataFrame") and isinstance(value, pandas.DataFrame):
        return value.head().to_string(index=False)
    if pandas is not None and hasattr(pandas, "Series") and isinstance(value, pandas.Series):
        return value.head().to_string()
    try:
        return repr(value)
    except Exception:
        return str(value)


def _capture_figures(kernel):
    pyplot = _get_pyplot()
    if pyplot is None:
        return []
    images = []
    try:
        fig_nums = pyplot.get_fignums()
        if not fig_nums:
            return images

        outputs_dir = os.path.join(kernel["project_dir"], "outputs")
        os.makedirs(outputs_dir, exist_ok=True)

        for fig_num in fig_nums:
            fig = pyplot.figure(fig_num)
            buf = io.BytesIO()
            fig.savefig(buf, format="png", bbox_inches="tight")
            png_bytes = buf.getvalue()
            kernel["plot_counter"] += 1
            filename = "plot_{:03d}.png".format(kernel["plot_counter"])
            output_rel = os.path.join("outputs", filename)
            output_abs = os.path.join(kernel["project_dir"], output_rel)
            with open(output_abs, "wb") as f:
                f.write(png_bytes)
            images.append(
                {
                    "mime": "image/png",
                    "base64": base64.b64encode(png_bytes).decode("ascii"),
                    "savedPath": output_rel.replace("\\", "/"),
                }
            )
    finally:
        try:
            pyplot.close("all")
        except Exception:
            pass
    return images


def _ensure_dirs(project_dir):
    for name in ("data", "outputs", ".cache"):
        os.makedirs(os.path.join(project_dir, name), exist_ok=True)


def _unsupported_input(*_args, **_kwargs):
    raise RuntimeError("input() is not supported in this notebook.")


def _get_pyplot():
    global plt
    pyplot_mod = sys.modules.get("matplotlib.pyplot")
    if pyplot_mod is None:
        return None
    plt = pyplot_mod
    return None if plt is _PANDAS_MISSING else plt


def _get_pandas():
    global pd
    pandas_mod = sys.modules.get("pandas")
    if pandas_mod is None:
        return None
    pd = pandas_mod
    return None if pd is _PANDAS_MISSING else pd
