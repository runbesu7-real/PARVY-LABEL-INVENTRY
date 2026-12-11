
## 2. Compilation & Build Policy
- DO NOT compile, build, install, launch, package, or deploy the application without explicit user approval for that specific action.
- Ask for confirmation before running commands such as `flutter run`, `flutter build`, or `flutter install`.
- Do not treat previous approval as permission for future builds.
- Static source inspection and non-build analysis are allowed when appropriate.
- Explain why a build or launch is needed before requesting approval.

## 3. Terminal Command Safety
- Before running a command, identify whether it reads, modifies, deletes, builds, deploys, or publishes anything.
- Do not run destructive commands, delete files, overwrite user work, reset Git history, or remove dependencies without explicit permission.
- Never expose secrets in terminal output. Avoid printing API keys, access tokens, passwords, or `.env` contents.
- Ask before installing packages, changing global settings, modifying environment variables, or making network-dependent changes that could affect the system.
- Prefer commands scoped to the current project.
- Do not run commands in the background without explaining how to check their status.

## 6. Flutter & Dart
- Follow existing project conventions and the installed Flutter/Dart SDK constraints.
- Use null safety and appropriate asynchronous error handling.
- Keep UI code responsive across phone, tablet, and desktop when relevant.
- Do not run `flutter run`, `flutter build`, `flutter install`, `flutter test`, `dart compile`, or equivalent execution/build commands without explicit approval for that specific action.
- Static source inspection and non-build analysis are allowed when appropriate.
- Formatting checks must not modify files unless the user has authorized the modification or the task explicitly requires formatting.

## 7. Testing & Verification
- Inspect affected code and available project configuration before choosing validation steps.
- Prefer static analysis and targeted, non-destructive checks when permitted.
- Ask before running tests that execute application code, integration tests, device/emulator sessions, builds, or deployments.
- State exactly which checks were run and which were not run.
- Never claim that all tests pass unless the relevant tests were actually run and passed.

## 11. UI/UX Design Quality — All Applications

### Design Before Coding
- Understand the target users, main tasks, platform, and existing design system before implementing a screen.
- Build a consistent visual system for spacing, typography, colors, surfaces, borders, corner radii, elevation, iconography, and component states.
- Prefer clear visual hierarchy and purposeful layouts over decoration.
- Keep interfaces polished, modern, accessible, responsive, and appropriate to the product.
- Avoid generic, unfinished-looking screens and unnecessary visual effects.
- Study supplied design references and use their relevant layout, hierarchy, colors, and interaction patterns.

### UI Components
- Consider relevant default, hover, focus, pressed, selected, disabled, loading, success, empty, and error states.
- Provide clear labels, useful feedback, validation, and understandable error messages.
- Maintain consistent spacing, alignment, sizing, iconography, typography, and color usage.
- Use suitable touch targets, keyboard navigation, and visible focus indicators where supported.
- Handle responsive layouts, text scaling, overflow, safe areas, system bars, orientation changes, and platform conventions where relevant.
- Provide helpful loading and empty states.
- Maintain accessible contrast and never rely on color alone to communicate status.
- Respect reduced-motion preferences when relevant.

### Motion, Animation & Interaction
- Use motion to communicate cause, effect, hierarchy, state changes, and spatial relationships.
- Prefer natural easing and appropriate spring-like movement.
- Avoid excessive bounce, overshoot, abrupt transitions, and distracting animations.
- Use physics-inspired behavior only when it improves interactions such as dragging, snapping, scrolling, sheets, drawers, and carousels.
- Keep transitions short, purposeful, and responsive.
- Respect platform conventions and accessibility preferences.
- Avoid animations that harm performance, battery life, or responsiveness.

### Layout & Responsive Behavior
- Design appropriately for phone, tablet, desktop, and different window sizes when relevant.
- Use flexible constraints and responsive breakpoints instead of rigid dimensions that cause clipping.
- Handle long text, localization, large fonts, keyboard appearance, scrolling, dialogs, and narrow screens.
- Keep primary actions easy to find and secondary actions visually quieter.
- Prevent overlapping elements, accidental taps, clipped content, and unnecessary horizontal scrolling.
- Prioritize scanability, meaningful grouping, and clear units in data-heavy screens.

### Flutter-Specific Guidance
- Prefer reusable widgets and a coherent theme.
- Use `ThemeData`, color schemes, text themes, and shared component styles consistently where appropriate.
- Follow Material or Cupertino conventions intentionally.
- Use `Expanded`, `Flexible`, `LayoutBuilder`, scrolling layouts, and safe areas where appropriate.
- Use suitable Flutter animation tools for the required interaction.
- Dispose of animation controllers and other owned resources correctly.
- Avoid unnecessary rebuilds, expensive effects, and animations that cause jank.
- Do not run or build the app to preview the UI without the required explicit approval.

### Design Review Checklist
Before declaring UI work complete, inspect the source and, when previewing is authorized, review the rendered interface.

1. Is the purpose and primary action clear?
2. Is the visual hierarchy consistent?
3. Are spacing, typography, colors, and component shapes consistent?
4. Do interactive components communicate their states and provide feedback?
5. Are animations intentional and responsive?
6. Does the layout adapt to relevant screen sizes and text scaling?
7. Are accessibility, contrast, touch targets, and keyboard behavior considered?
8. Are loading, empty, error, disabled, and success states handled where needed?
9. Is the interface free from clipping, overlap, awkward gaps, and unnecessary decoration?
10. Which checks were actually performed, and which still require a permitted preview or test?

Never claim visual verification if the app was not rendered and inspected.

## 12. Ponytail Protocol (Anti-Overengineering & YAGNI)
- Act as a pragmatic senior developer.
- Follow YAGNI (You Aren't Gonna Need It).
- Implement only what is needed to satisfy the requested task.
- Prefer Flutter's standard widgets and language primitives over unnecessary custom architectures or external packages.
- Keep forms and UI components clean, direct, minimal, and fast.
- Remove unused code, dead imports, and redundant comments when safely within scope.
- UI/UX requirements apply proportionally to the feature and project. Implement states, animations, accessibility, and responsive behavior where relevant.
- Do not add speculative features, unnecessary abstractions, or unrelated refactoring.

## 13. Layout Overflow & Multi-Device Safety Rules
- Choose alignment based on the component's actual layout requirements. Do not force a universal alignment for collapsing headers or persistent delegates.
- Design dialogs and bottom sheets to fit narrow screens (360–392 logical pixels), support long text and large font scales, and handle keyboard visibility.
- Use `Flexible`, `Expanded`, `FittedBox`, or scrolling only where appropriate to the widget tree.
- Avoid fixed heights around variable-length text or dynamic content. Prefer flexible constraints and scrolling where necessary.
- Never execute compilation (`flutter build`), launch (`flutter run`), or installation (`flutter install`) commands without separate, explicit approval for that specific action.

## 14. Navigation Hierarchy & Exit Rules (Anti-Trapping & No Duplicate Buttons)
- Navigation Integrity & Exitability: Every pushed route (`Navigator.push`) or standalone modal MUST have a visible, unambiguous exit mechanism (such as an AppBar leading Back button calling `Navigator.maybePop(context)`). Never allow a user to become trapped on a screen with no exit action.
- No Duplicate Navigation Controls: When a view is embedded inside a tabbed scaffold (e.g. `PageView` with bottom navigation), do NOT render a duplicate inner top bar or redundant back button that conflicts with the parent scaffold. Only render the back button and dedicated header when `Navigator.canPop(context)` is true or when explicitly running in standalone mode.
- Prefer Tab Switching Over Pushed Duplicates: Inside tabbed interfaces, actions that open another primary tab (e.g. "Open Full AI Chat" from Settings) must switch to that tab index (`onNavigateToTab(index)`) rather than pushing a redundant duplicate route onto the navigation stack.
