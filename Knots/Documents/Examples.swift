extension Page {
    static func examples() -> [Page] {
        var trip = Page(.board, title: "A week in Lisbon")
        trip.lanes = [
            Lane(
                title: "To do",
                cards: ["Book the night train", "Find a tile workshop", "Reserve a table at Prado"].map {
                    Row(text: $0)
                }),
            Lane(
                title: "Doing",
                cards: ["Map the Alfama walk", "Pick a beach for Friday"].map { Row(text: $0) }),
            Lane(title: "Done", cards: ["Confirm the apartment", "Save offline maps"].map { Row(text: $0) }),
        ]
        var list = Page(.list, title: "Saturday market")
        list.rows = ["Sourdough", "Lemons", "Fresh basil", "Olive oil", "Blood oranges", "Sea salt"]
            .enumerated().map { Row(text: $0.element, checked: $0.offset < 2) }
        var note = Page(.note, title: "The quiet hour")
        note.text =
            "A little space before the day begins.\n\nCoffee on the balcony, a page in the sketchbook, and no notifications before nine."
        var bikes = Page(.note, title: "Bike routes")
        bikes.text = "Along the river to the old mill.\n\nTake the ferry back before sunset."
        return [trip, list, note, bikes]
    }
}
