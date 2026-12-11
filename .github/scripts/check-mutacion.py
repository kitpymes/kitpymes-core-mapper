"""Falla si la puntuación de mutación de algún informe de Stryker está por debajo del umbral,
o si no hay exactamente un informe por cada proyecto mutado.

Uso: python check-mutacion.py <umbral> <esperados> <informe.json> [<informe.json> ...]

<esperados> es el número de proyectos que se han mutado: si falta algún informe, no se da por
bueno (un informe que no se genera no puede pasar en verde).
La puntuación es la de Stryker: (Killed + Timeout) / (Killed + Timeout + Survived + NoCoverage).
Los mutantes que no compilan o que se ignoran no cuentan.
"""
import json
import sys


def score(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    detected = undetected = 0
    for file in data["files"].values():
        for mutant in file["mutants"]:
            status = mutant["status"]
            if status in ("Killed", "Timeout"):
                detected += 1
            elif status in ("Survived", "NoCoverage"):
                undetected += 1
    total = detected + undetected
    if total == 0:
        raise SystemExit(f"{path}: sin mutantes que contar; no se puede comprobar el umbral.")
    return 100.0 * detected / total


def main(args):
    if len(args) < 2:
        raise SystemExit("Uso: check-mutacion.py <umbral> <esperados> <informe.json> [...]")
    threshold = float(args[0])
    expected = int(args[1])
    paths = args[2:]
    if expected < 1:
        raise SystemExit("No se ha mutado ningún proyecto: no hay nada que comprobar.")
    if len(paths) != expected:
        raise SystemExit(f"Se esperaban {expected} informes de mutación y hay {len(paths)}.")
    failed = False
    for path in paths:
        value = score(path)
        ok = value >= threshold
        failed |= not ok
        print(f"{path}: {value:.2f} % ({'pasa' if ok else 'por debajo de'} el {threshold:g} %)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
