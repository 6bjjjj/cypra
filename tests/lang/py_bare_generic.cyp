# A generic class in an annotation without type arguments, as Python programs write it
from __future__ import annotations
from typing import Generic, TypeVar
from dataclasses import dataclass
import numpy as np
from numpy import ndarray

T = TypeVar("T")

class Queue(Generic[T]):
    def __init__(self) -> None: self.items: list[T] = []
    def put(self, x: T) -> None: self.items.append(x)
    def get(self) -> T: return self.items.pop(0)

@dataclass
class Layer:
    weights: np.ndarray
    name: str = "layer"

def scale(x: np.ndarray, f: float) -> np.ndarray: return x * f
def total(x: ndarray | None = None) -> float:
    if x is None: return 0.0
    y: np.ndarray = x + 1.0
    return float(y.sum())
def drain(q: Queue) -> int:
    n = 0
    while q.items: n += q.get()
    return n
def shapes(xs: list[np.ndarray]) -> list[int]: return [len(x) for x in xs]

a = np.array([1.0, 2.0, 3.0])
print(scale(a, 2.0), total(a), total(), shapes([a, a]), Layer(a).weights.sum(), Layer(a, "b").name)
q = Queue[int]()
q.put(4)
q.put(5)
print(drain(q))
