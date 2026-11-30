import Foundation

/// Builds Google Flights' `tfs` URL parameter — a base64url protobuf that
/// describes the search (or, for booking links, a fixed itinerary).
///
/// Field layout (from `fli/search/_proto.py`):
///
///     1 = 28 (const)    2 = 2 (const)    3 = segment (repeated)
///     8 = passenger kind (repeated)      9 = cabin
///     14 = 1 (const)    16 = max-u64 pin (booking links only)
///     19 = 2 one-way / 1 round trip
///
///     segment: 2 = date, 5 = stop ceiling, 4 = pinned leg (repeated),
///              13 = origin, 14 = destination
enum TFS {
    struct PinnedLeg: Hashable {
        var origin: String
        var date: String
        var destination: String
        var airline: String
        var flightNumber: String

        init(origin: String, date: String, destination: String, airline: String, flightNumber: String) {
            self.origin = origin
            self.date = date
            self.destination = destination
            self.airline = airline
            self.flightNumber = flightNumber
        }

        init(_ leg: FlightLeg) {
            self.init(
                origin: leg.departureAirport,
                date: leg.departure.date.iso,
                destination: leg.arrivalAirport,
                airline: leg.airlineCode,
                flightNumber: leg.flightNumber
            )
        }
    }

    static func writeSegment(
        into w: inout ProtoWriter,
        origins: [String],
        destinations: [String],
        date: String,
        legs: [PinnedLeg] = [],
        maxStops: UInt64? = nil
    ) {
        w.messageField(3) { s in
            s.stringField(2, date)
            if let maxStops { s.varintField(5, maxStops) }
            for leg in legs {
                s.messageField(4) { l in
                    l.stringField(1, leg.origin)
                    l.stringField(2, leg.date)
                    l.stringField(3, leg.destination)
                    l.stringField(5, leg.airline)
                    l.stringField(6, leg.flightNumber)
                }
            }
            for code in origins {
                s.messageField(13) { a in
                    a.varintField(1, 1)
                    a.stringField(2, code)
                }
            }
            for code in destinations {
                s.messageField(14) { a in
                    a.varintField(1, 1)
                    a.stringField(2, code)
                }
            }
        }
    }

    static func envelope(
        segments: (inout ProtoWriter) -> Void,
        isOneWay: Bool,
        passengers: [UInt64],
        cabin: Int,
        pinMaxU64: Bool = false
    ) -> String {
        var w = ProtoWriter()
        w.varintField(1, 28)
        w.varintField(2, 2)
        segments(&w)
        for kind in passengers { w.varintField(8, kind) }
        w.varintField(9, UInt64(cabin))
        w.varintField(14, 1)
        if pinMaxU64 {
            w.messageField(16) { $0.varintField(1, UInt64.max) }
        }
        w.varintField(19, isOneWay ? 2 : 1)
        return w.data.base64URLEncodedUnpadded()
    }

    /// The search token. With `pinnedOutbound` set, Google returns return
    /// flights priced together with that outbound.
    static func searchToken(for query: FlightQuery, pinnedOutbound: Flight? = nil) -> String {
        let stops = query.maxStops.tfsValue
        return envelope(
            segments: { w in
                writeSegment(
                    into: &w,
                    origins: query.origins,
                    destinations: query.destinations,
                    date: query.departureDate.iso,
                    legs: pinnedOutbound?.legs.map(PinnedLeg.init) ?? [],
                    maxStops: stops
                )
                if let returnDate = query.returnDate {
                    writeSegment(
                        into: &w,
                        origins: query.destinations,
                        destinations: query.origins,
                        date: returnDate.iso,
                        maxStops: stops
                    )
                }
            },
            isOneWay: query.tripType == .oneWay,
            passengers: query.passengers.codes,
            cabin: query.cabin.rawValue
        )
    }

    /// Token for `google.com/travel/flights/booking?tfs=…`, which opens a
    /// specific itinerary with its fare/vendor options.
    static func bookingToken(segments: [[PinnedLeg]], passengers: [UInt64] = [1], cabin: Int = 1) -> String? {
        guard !segments.isEmpty, segments.allSatisfy({ !$0.isEmpty }) else { return nil }
        return envelope(
            segments: { w in
                for seg in segments {
                    writeSegment(
                        into: &w,
                        origins: [seg[0].origin],
                        destinations: [seg[seg.count - 1].destination],
                        date: seg[0].date,
                        legs: seg
                    )
                }
            },
            isOneWay: segments.count == 1,
            passengers: passengers,
            cabin: cabin,
            pinMaxU64: true
        )
    }

    static let pageBase = "https://www.google.com/travel/flights"

    static func pageURL(tfs: String, query: FlightQuery) -> URL {
        URL(string: "\(pageBase)?tfs=\(tfs)&hl=\(query.language)&gl=\(query.country)&curr=\(query.currency)")!
    }
}
