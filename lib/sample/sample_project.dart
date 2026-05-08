import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../models/notebook_models.dart';

const String sampleCsv = 'x,y\n1,2\n2,4\n3,6\n4,8\n5,10\n';

const String sampleJpegBase64 =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABALDwwMDwwQEBESEhQUGBYSFxcaGhoaGhohIyEh'
    'ISEhISIiISEiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiL/2wBDARESEhUYGBcaGiIi'
    'IiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiIiL/wAARCAAQABAD'
    'ASIAAhEBAxEB/8QAFQABAQAAAAAAAAAAAAAAAAAAAAb/xAAUEAEAAAAAAAAAAAAAAAAAAAA'
    'A/9oADAMBAAIQAxAAAAG6f//EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAQUCr//EAB'
    'QRAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQMBAT8Bq//EABQRAQAAAAAAAAAAAAAAAAAAAAD/'
    '2gAIAQIBAT8Bq//EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEABj8Cf//Z';

NotebookDocument buildSampleNotebook(String projectId, String name) {
  final uuid = const Uuid();
  return NotebookDocument(
    id: projectId,
    name: name,
    createdAt: DateTime.now().toUtc(),
    updatedAt: DateTime.now().toUtc(),
    cells: [
      NotebookCell(
        id: uuid.v4(),
        type: NotebookCell.typeMarkdown,
        source: '''
# Welcome to EduPy

This sample notebook demonstrates offline Python execution with pandas, numpy,
matplotlib, scikit-learn, and OpenCV.
''',
        outputs: CellOutput.empty(),
      ),
      NotebookCell(
        id: uuid.v4(),
        source: '''
import pandas as pd
df = pd.read_csv("data/sample.csv")
df.head()
''',
        outputs: CellOutput.empty(),
      ),
      NotebookCell(
        id: uuid.v4(),
        source: '''
import numpy as np
np.arange(10) ** 2
''',
        outputs: CellOutput.empty(),
      ),
      NotebookCell(
        id: uuid.v4(),
        source: '''
import matplotlib.pyplot as plt
plt.plot(df["x"], df["y"], marker="o")
plt.title("Sample Plot")
plt.xlabel("x")
plt.ylabel("y")
plt.grid(True)
''',
        outputs: CellOutput.empty(),
      ),
      NotebookCell(
        id: uuid.v4(),
        source: '''
from sklearn.datasets import make_classification
from sklearn.model_selection import train_test_split
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score

X, y = make_classification(n_samples=200, n_features=4, random_state=42)
X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.3, random_state=42)
model = LogisticRegression(max_iter=200)
model.fit(X_train, y_train)
pred = model.predict(X_test)
accuracy_score(y_test, pred)
''',
        outputs: CellOutput.empty(),
      ),
      NotebookCell(
        id: uuid.v4(),
        source: '''
import cv2
import matplotlib.pyplot as plt

img = cv2.imread("data/sample.jpg")
gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
plt.imshow(gray, cmap="gray")
plt.axis("off")
''',
        outputs: CellOutput.empty(),
      ),
    ],
  );
}

Uint8List decodeSampleImageBytes() {
  return base64Decode(sampleJpegBase64);
}
