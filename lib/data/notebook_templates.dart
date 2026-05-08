import 'dart:convert';

import '../models/notebook_models.dart';

/// Starter notebooks aligned with packages in `android/app/build.gradle.kts`
/// (NumPy, Pandas, Matplotlib, Seaborn, SciPy, scikit-learn, OpenCV headless).
abstract class NotebookTemplates {
  /// Template ids — Home screen lists [items] order (see [items]).
  static const stdlibBasics = 'tpl_stdlib';
  static const markdownNotes = 'tpl_markdown';
  static const numpyIntro = 'tpl_numpy';
  static const pandasIntro = 'tpl_pandas';
  static const matplotlibIntro = 'tpl_matplotlib';
  static const seabornIntro = 'tpl_seaborn';
  static const scipyIntro = 'tpl_scipy';
  static const sklearnIntro = 'tpl_sklearn';
  static const opencvIntro = 'tpl_opencv';
  static const dataVizCombo = 'tpl_data_viz_combo';
  static const librariesTour = 'tpl_all_libs_tour';

  static List<({String id, String title, String blurb})> items() => [
        (
          id: stdlibBasics,
          title: '1 · Python standard library',
          blurb:
              'json, pathlib, datetime, math — built-ins only (no pip packages).',
        ),
        (
          id: markdownNotes,
          title: '2 · Markdown notebook',
          blurb:
              'Notes-heavy layout with sample headings, lists, and a code cell.',
        ),
        (
          id: numpyIntro,
          title: '3 · NumPy arrays',
          blurb:
              'ndarray shapes, slicing, aggregates — matches numpy in the APK.',
        ),
        (
          id: pandasIntro,
          title: '4 · Pandas tables',
          blurb:
              'DataFrames, CSV from data/, basic stats — pandas in Chaquopy.',
        ),
        (
          id: matplotlibIntro,
          title: '5 · Matplotlib plots',
          blurb:
              'Quick line chart; figures captured to outputs like other runs.',
        ),
        (
          id: seabornIntro,
          title: '6 · Seaborn graphics',
          blurb:
              'Statistical plot on synthetic data; seaborn installs with Gradle.',
        ),
        (
          id: scipyIntro,
          title: '7 · SciPy stats',
          blurb:
              'Normal CDF/PDF snippets — scipy is bundled with the app.',
        ),
        (
          id: sklearnIntro,
          title: '8 · scikit-learn model',
          blurb:
              'Tiny LinearRegression example on toy data (sklearn in build).',
        ),
        (
          id: opencvIntro,
          title: '9 · OpenCV (headless)',
          blurb:
              'Synthetic image + rectangle; cv2 from opencv-python-headless.',
        ),
        (
          id: dataVizCombo,
          title: '10 · NumPy + Pandas + Matplotlib',
          blurb:
              'Combined mini workflow loading CSV if present then plotting.',
        ),
        (
          id: librariesTour,
          title: '11 · All bundled libraries smoke test',
          blurb:
              'Short cells touching numpy, pandas, matplotlib, seaborn, '
              'scipy, sklearn, and cv2.',
        ),
      ];

  static NotebookDocument build({
    required String templateId,
    required String projectId,
    required String projectName,
  }) {
    final now = DateTime.now().toUtc();

    NotebookDocument doc(List<NotebookCell> cells) => NotebookDocument(
          id: projectId,
          name: projectName,
          createdAt: now,
          updatedAt: now,
          cells: cells,
        );

    switch (templateId) {
      case markdownNotes:
        return doc([
          NotebookCell(
            id: 'md',
            type: NotebookCell.typeMarkdown,
            source: '# EduPy Markdown\n\n'
                'Explain your lesson here. Use lists, **bold**, `code`, and headings.\n',
            outputs: CellOutput.empty(),
          ),
          NotebookCell(
            id: 'code',
            type: NotebookCell.typeCode,
            source: "print('Code cell below your notes ✓')\n",
            outputs: CellOutput.empty(),
          ),
        ]);

      case stdlibBasics:
        return doc([
          _md(
            '# Standard library\n\n'
            'No NumPy/Pandas needed — pathlib, json, datetime, math.',
          ),
          _py(
            r'''
import json
import math
from datetime import datetime, timezone
from pathlib import Path

p = Path("data")
print("data dir exists:", p.exists())
blob = {"t": datetime.now(timezone.utc).isoformat(), "pi": math.pi}
print(json.dumps(blob)[:120])
'''
                .trim(),
          ),
        ]);

      case numpyIntro:
        return doc([
          _md(
            '# NumPy\n'
            '`numpy` ships with EduPy builds (see Gradle Chaquopy `pip`).',
          ),
          _py(
            r'''
import numpy as np

a = np.arange(12, dtype=float).reshape(3, 4)
print("shape:", a.shape)
print("row sums:", a.sum(axis=1))
print("broadcast:", (a[:, :2] * 2.0)[0])
'''
                .trim(),
          ),
        ]);

      case pandasIntro:
        return doc([
          _md(
            '# Pandas\n'
            'Use `data/your.csv` via path relative to the project folder.',
          ),
          _py(
            r'''
import os

import pandas as pd

csv_path = "data/sample.csv"
if os.path.isfile(csv_path):
    df = pd.read_csv(csv_path)
    print(df.head())
    print(df.describe(include="all").to_string()[:600])
else:
    df = pd.DataFrame({"x": range(5), "y": [i**2 for i in range(5)]})
    print(df.to_string(index=False))
'''
                .trim(),
          ),
        ]);

      case matplotlibIntro:
        return doc([
          _md('# Matplotlib\nCreate a plot; EduPy captures the active figure.'),
          _py(
            r'''
import matplotlib.pyplot as plt
import numpy as np

x = np.linspace(0, 2 * np.pi, 80)
y = np.sin(x)
plt.figure(figsize=(5, 2.8))
plt.plot(x, y, label="sin")
plt.title("Matplotlib demo")
plt.legend(loc="upper right")
plt.tight_layout()
plt.show()
'''
                .trim(),
          ),
        ]);

      case seabornIntro:
        return doc([
          _md(
            '# Seaborn\n'
            '`seaborn` layers on matplotlib and pandas — this notebook uses '
            'synthetic data only (no downloads).',
          ),
          _py(
            r'''
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
import seaborn as sns

sns.set_theme(style="whitegrid")
rng = np.random.default_rng(7)
df = pd.DataFrame({"x": rng.uniform(0, 10, 90)})
df["y"] = 2.4 * df["x"] + rng.normal(scale=3.8, size=90)
plt.figure(figsize=(5, 3))
sns.regplot(
    data=df,
    x="x",
    y="y",
    scatter_kws={"s": 16, "alpha": 0.65},
)
plt.title("Seaborn regplot (offline)")
plt.tight_layout()
plt.show()
'''
                .trim(),
          ),
        ]);

      case scipyIntro:
        return doc([
          _md(
            '# SciPy\nStatistics helpers from `scipy.stats` '
            '(full SciPy is large; stick to documented APIs).',
          ),
          _py(
            r'''
import numpy as np
from scipy import stats

data = np.array([12, 14, 11, 16, 15, 19, 22])
des = stats.describe(data)
print(
    "nobs/mean/variance/skew:",
    des.nobs,
    round(des.mean, 4),
    round(des.variance, 4),
    round(des.skewness, 4),
)
dist = stats.norm(loc=0, scale=1)
print("P(Z < 1.645):", round(dist.cdf(1.645), 4))
'''
                .trim(),
          ),
        ]);

      case sklearnIntro:
        return doc([
          _md(
            '# scikit-learn\n'
            '`sklearn` is included for teaching simple ML pipelines.',
          ),
          _py(
            r'''
import numpy as np
from sklearn.linear_model import LinearRegression
from sklearn.metrics import r2_score

rng = np.random.default_rng(0)
X = rng.uniform(size=(40, 1)) * 4
noise = rng.normal(scale=0.4, size=40)
y = 2.3 * X.ravel() + 0.6 + noise
model = LinearRegression().fit(X, y)
y_hat = model.predict(X)
print("coef/intercept:", round(model.coef_[0], 3), round(model.intercept_, 3))
print("r2:", round(r2_score(y, y_hat), 3))
'''
                .trim(),
          ),
        ]);

      case opencvIntro:
        return doc([
          _md(
            '# OpenCV (headless)\n'
            'Use `opencv-python-headless`; no GUI windows — arrays & file I/O.',
          ),
          _py(
            r'''
import numpy as np
import cv2

img = np.zeros((96, 128, 3), dtype=np.uint8)
cv2.rectangle(img, (16, 16), (112, 80), (255, 120, 0), thickness=3)
blur = cv2.GaussianBlur(img, ksize=(5, 5), sigmaX=0)
print("orig mean", img.mean(axis=(0, 1)))
print("blur mean", blur.mean(axis=(0, 1)))
'''
                .trim(),
          ),
        ]);

      case dataVizCombo:
        return doc([
          _md(
            '# Combined stack\n'
            'NumPy + Pandas (+ Matplotlib optional if CSV exists).',
          ),
          _py(
            r'''
import os

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

path = "data/sample.csv"
if os.path.isfile(path):
    df = pd.read_csv(path)
    cols = df.select_dtypes(include="number").columns
    print("columns:", df.columns[:6].tolist(), "...")
else:
    n = np.arange(20)
    df = pd.DataFrame({"step": n, "val": np.exp(-n / 8.0)})
    print("(no CSV) built toy frame")

num = df.select_dtypes(include="number")
plt.figure(figsize=(5, 2.8))
if num.shape[1] >= 2:
    plt.plot(num.iloc[:, 0], num.iloc[:, 1], marker=".")
    plt.xlabel(str(num.columns[0]))
    plt.ylabel(str(num.columns[1]))
elif num.shape[1] == 1:
    plt.plot(num.iloc[:, 0], marker=".")
    plt.ylabel(str(num.columns[0]))
else:
    plt.text(0.5, 0.5, "No numeric columns", ha="center")
plt.tight_layout()
plt.show()
'''
                .trim(),
          ),
        ]);

      case librariesTour:
        return doc([
          _md(
            '# Smoke test · APK libraries\n'
            'Run top to bottom: numpy → pandas → matplotlib → seaborn → '
            'scipy → sklearn → OpenCV.',
          ),
          _py(
            r'''
import numpy as np

print("numpy", np.array([1, 2]).sum())
'''
                .trim(),
          ),
          _py(
            r'''
import pandas as pd

print("pandas rows", len(pd.DataFrame({"a": [1, 2, 3]})))
'''
                .trim(),
          ),
          _py(
            r'''
import matplotlib.pyplot as plt

plt.plot([1, 2, 3], [1, 4, 2])
plt.title("matplotlib")
plt.tight_layout()
plt.show()
'''
                .trim(),
          ),
          _py(
            r'''
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
import seaborn as sns

rng = np.random.default_rng(1)
_demo = pd.DataFrame({"score": rng.normal(70, 10, 24)})
sns.set_theme(style="ticks")
plt.figure(figsize=(4.5, 2.8))
sns.histplot(_demo["score"], kde=True)
plt.xlabel("score")
plt.tight_layout()
plt.show()
'''
                .trim(),
          ),
          _py(
            r'''
from scipy.stats import entropy

print("scipy entropy", round(entropy([0.25, 0.25, 0.25, 0.25], base=2), 3))
'''
                .trim(),
          ),
          _py(
            r'''
from sklearn.preprocessing import StandardScaler

s = StandardScaler().fit([[1], [3], [5]])
print("sklearn mean", round(s.mean_[0], 3))
'''
                .trim(),
          ),
          _py(
            r'''
import numpy as np
import cv2

z = cv2.flip(np.arange(24, dtype="uint8").reshape(6, 4), 1)
print("opencv flip shape", z.shape)
'''
                .trim(),
          ),
        ]);

      default:
        return doc([
          _md(
            '# Template\n'
            'Unknown template id — reopen **From template** on Home and pick 1–11.',
          ),
          _py(
            r'''
import json
import math
from pathlib import Path

here = Path("data")
print("data/ exists:", json.dumps(here.is_dir()))
print("sqrt(50):", math.isclose(math.sqrt(50), math.hypot(5, 5)))
'''
                .trim(),
          ),
        ]);
    }
  }

  static NotebookCell _md(String source) => NotebookCell(
        id: 'md',
        type: NotebookCell.typeMarkdown,
        source: source,
        outputs: CellOutput.empty(),
      );

  static NotebookCell _py(String source) => NotebookCell(
        id: 'code',
        type: NotebookCell.typeCode,
        source: '${source.trim()}\n',
        outputs: CellOutput.empty(),
      );

  /// For tests or previews: raw JSON map string.
  static String jsonPreview(String templateId) {
    final d = build(
      templateId: templateId,
      projectId: 'preview',
      projectName: 'Preview',
    );
    return JsonEncoder.withIndent('  ').convert(d.toJson());
  }
}
