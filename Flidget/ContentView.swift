import SwiftUI
import WidgetKit

struct ContentView: View {
    @State private var flightNumber = ""
    @State private var savedFlights: [String] = []
    @State private var errorMessage: String?
    @State private var showGuide = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Track a flight on your Home Screen.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        TextField("Flight number, e.g. UA1759", text: $flightNumber)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .submitLabel(.done)
                            .focused($fieldFocused)
                            .onSubmit(addFlight)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

                        Button(action: addFlight) {
                            Label("Add to Home Screen", systemImage: "rectangle.stack.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(flightNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Add a flight")
                }

                Section {
                    if savedFlights.isEmpty {
                        Text("No flights yet. Add one above, then put the widget on your Home Screen.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(savedFlights, id: \.self) { number in
                            HStack {
                                Image(systemName: "airplane")
                                    .foregroundStyle(.tint)
                                Text(number)
                                    .font(.headline.monospaced())
                                Spacer()
                            }
                        }
                        .onDelete(perform: deleteFlights)
                    }
                } header: {
                    Text("Saved flights")
                } footer: {
                    Text("Swipe left on a row to remove it.")
                }

                Section {
                    Button {
                        showGuide = true
                    } label: {
                        Label("How to add the widget", systemImage: "questionmark.circle")
                    }
                }
            }
            .navigationTitle("Flidget")
            .onAppear {
                savedFlights = SharedStore.savedFlights
            }
            .sheet(isPresented: $showGuide) {
                GuideView(flights: savedFlights)
            }
        }
    }

    private func addFlight() {
        guard let clean = SharedStore.addFlight(flightNumber) else {
            errorMessage = "Enter a flight number like UA1759 or AS673."
            return
        }
        errorMessage = nil
        flightNumber = ""
        fieldFocused = false
        savedFlights = SharedStore.savedFlights
        SharedStore.setPendingFlight(clean)
        WidgetCenter.shared.reloadAllTimelines()
        showGuide = true
        // Ask for a reload more than once: iOS can drop a single request.
        Task {
            for _ in 0..<4 {
                try? await Task.sleep(for: .seconds(1.2))
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        // Fetch the data now so the widget can show it as soon as the app is done.
        Task {
            do {
                let lookup = try await FlightAPI.shared.fetch(flightNumber: clean)
                SharedStore.saveCachedFlight(CachedFlight(lookup: lookup, fetchedAt: Date()), for: clean)
            } catch {
                // The widget will try the request itself when it reloads.
            }
            SharedStore.setPendingFlight(nil)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func deleteFlights(at offsets: IndexSet) {
        for index in offsets {
            let number = savedFlights[index]
            SharedStore.removeFlight(number)
            SharedStore.removeCachedFlight(number)
        }
        savedFlights = SharedStore.savedFlights
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct GuideView: View {
    let flights: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Your flight is saved. Now put the widget on your Home Screen.")
                        .font(.subheadline)
                }

                Section("Steps") {
                    step(1, "Go to the Home Screen and long-press an empty area.")
                    step(2, "Tap + in the corner, find Flidget, and add the widget.")
                    step(3, "Long-press the new widget, tap Edit Widget, and pick your flight.")
                }

                if !flights.isEmpty {
                    Section("Your saved flights") {
                        ForEach(flights, id: \.self) { number in
                            Text(number)
                                .font(.headline.monospaced())
                        }
                    }
                }

                Section {
                    Text("iOS does not let an app place a widget for you. The widget uses the newest saved flight by default, or the one you pick in Edit Widget.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Add the Widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(.tint)
                .frame(width: 20)
            Text(text)
        }
    }
}
