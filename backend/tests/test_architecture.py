"""The dependency rule of Clean Architecture, enforced on the source tree.

    presentation -> application -> domain <- infrastructure

Inner layers never import outer ones. The only place where presentation may name a concrete
infrastructure class is the composition root, presentation/api/dependencies.py.
"""
import ast
from pathlib import Path

import pytest

APP = Path(__file__).resolve().parents[1] / "app"
COMPOSITION_ROOT = "presentation/api/dependencies.py"

# layer -> the app packages it must NOT import
FORBIDDEN = {
    "domain": ("application", "infrastructure", "presentation", "core", "shared"),
    "application": ("infrastructure", "presentation"),
    "infrastructure": ("application", "presentation"),
}


def _imports(path: Path) -> set[str]:
    found = set()
    for node in ast.walk(ast.parse(path.read_text())):
        if isinstance(node, ast.ImportFrom) and node.module and node.level == 0:
            found.add(node.module)
        elif isinstance(node, ast.Import):
            found.update(alias.name for alias in node.names)
    return found


def _app_package(module: str) -> str | None:
    parts = module.split(".")
    return parts[1] if parts[0] == "app" and len(parts) > 1 else None


def _violations(layer: str, forbidden: tuple[str, ...], allowed_files: tuple[str, ...] = ()) -> list[str]:
    problems = []
    for path in sorted((APP / layer).rglob("*.py")):
        relative = path.relative_to(APP).as_posix()
        if relative in allowed_files:
            continue
        for module in _imports(path):
            if _app_package(module) in forbidden:
                problems.append(f"{relative} imports {module}")
    return problems


@pytest.mark.parametrize("layer", sorted(FORBIDDEN))
def test_inner_layers_do_not_import_outer_ones(layer):
    assert _violations(layer, FORBIDDEN[layer]) == []


def test_presentation_reaches_infrastructure_only_through_the_composition_root():
    assert _violations("presentation", ("infrastructure",), allowed_files=(COMPOSITION_ROOT,)) == []


def test_domain_depends_on_the_standard_library_only():
    third_party = {"pydantic", "sqlmodel", "sqlalchemy", "fastapi", "structlog", "httpx"}
    problems = [
        f"{path.relative_to(APP).as_posix()} imports {module}"
        for path in sorted((APP / "domain").rglob("*.py"))
        for module in _imports(path)
        if module.split(".")[0] in third_party
    ]
    assert problems == []


# Libraries that belong to one concrete technology: they live in infrastructure behind a port.
TECHNOLOGY_LIBRARIES = {"bcrypt", "jose", "sqlalchemy", "sqlmodel", "google", "httpx", "redis", "cryptography", "jwt"}


def test_application_uses_no_technology_library_directly():
    problems = [
        f"{path.relative_to(APP).as_posix()} imports {module}"
        for path in sorted((APP / "application").rglob("*.py"))
        for module in _imports(path)
        if module.split(".")[0] in TECHNOLOGY_LIBRARIES
    ]
    assert problems == []


def test_repositories_stage_changes_and_never_commit():
    """Where a business operation begins and ends is decided by the application layer (Unit of Work)."""
    problems = [
        f"{path.relative_to(APP).as_posix()}:{node.lineno}"
        for path in sorted((APP / "infrastructure" / "repositories").rglob("*.py"))
        for node in ast.walk(ast.parse(path.read_text()))
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr in ("commit", "rollback")
    ]
    assert problems == []


def test_endpoints_do_not_reach_into_service_internals():
    problems = [
        f"{path.relative_to(APP).as_posix()}:{node.lineno} uses .{node.attr}"
        for path in sorted((APP / "presentation" / "api" / "v1" / "endpoints").rglob("*.py"))
        for node in ast.walk(ast.parse(path.read_text()))
        if isinstance(node, ast.Attribute) and node.attr.endswith("_repo") and isinstance(node.value, ast.Name)
        and node.value.id.endswith("service")
    ]
    assert problems == []
