// ChildrenWorkView+Children.swift
// The Work page's children: a column on the iPad and Mac, a menu on an
// iPhone, each with her open count and how many are old. Split from the view
// for SwiftLint's type-length limit.

import SwiftUI

extension ChildrenWorkView {

    // MARK: - Children

    func childList(_ board: ChildrenWorkBoard, childID: UUID?) -> some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(board.children) { child in
                    Button {
                        selectedChildID = child.id
                    } label: {
                        childLabel(child, isSelected: child.id == childID)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(child.id == childID ? Color.accentColor.opacity(0.15) : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(child.id == childID ? .isSelected : [])
                }
            }
            .padding(8)
        }
    }

    func childLabel(_ child: ChildrenWorkBoard.Child, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Text(child.name)
                .fontWeight(isSelected ? .bold : .regular)
                .frame(maxWidth: .infinity, alignment: .leading)
            if child.oldCount > 0 {
                Text("\(child.oldCount) old")
                    .font(.scaled(.caption, mac: 12))
                    .foregroundStyle(.orange)
            }
            Text("\(child.openCount)")
                .font(.scaled(.caption, mac: 12).monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
        }
        .accessibilityElement(children: .combine)
    }

    func childMenu(_ board: ChildrenWorkBoard, childID: UUID?) -> some View {
        Menu {
            ForEach(board.children) { child in
                Button {
                    selectedChildID = child.id
                } label: {
                    let old = child.oldCount > 0 ? ", \(child.oldCount) old" : ""
                    Text("\(child.name) (\(child.openCount)\(old))")
                }
            }
        } label: {
            HStack {
                Text(board.child(childID)?.name ?? "Choose a child")
                    .font(.headline)
                Image(systemName: "chevron.down")
                    .font(.caption)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }
}
