/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

#include "spotlightunits.h"

#include "spotlightmath.h"

#include <KLocalizedString>

#include <QHash>
#include <QRegularExpression>

#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
enum Category { Length, Area, Volume, Mass, Temperature, Speed, Time, Data, DataRate, Pressure, Energy, Power, Angle, Fuel, Frequency };

struct Unit {
    const char *id;
    Category category;
    const char *symbol;
    // value in base units = (value + offset) * factor; with Fuel a negative
    // factor marks a distance per volume, whose base (L/100 km) is its
    // reciprocal.
    double factor;
    double offset;
    // Names, separated by "|". Those starting with "=" match this case only.
    const char *names;
    // The units offered for a quantity on its own, best first.
    const char *offers;
};

constexpr double pi = 3.14159265358979323846;

const Unit units[] = {
    {"nm", Length, "nm", 1e-9, 0, "nm|nanometer|nanometers|nanometre|nanometres|nanometro|nanometri", "um mm"},
    {"um", Length, "µm", 1e-6, 0, "µm|um|micrometer|micrometers|micron|microns|micrometro|micrometri", "mm nm"},
    {"mm", Length, "mm", 1e-3, 0, "mm|millimeter|millimeters|millimetre|millimetres|millimetro|millimetri", "cm in m"},
    {"cm", Length, "cm", 1e-2, 0, "cm|centimeter|centimeters|centimetre|centimetres|centimetro|centimetri", "in mm m ft"},
    {"dm", Length, "dm", 0.1, 0, "dm|decimeter|decimeters|decimetro|decimetri", "cm m"},
    {"m", Length, "m", 1, 0, "m|meter|meters|metre|metres|metro|metri", "ft cm yd km in"},
    {"km", Length, "km", 1000, 0, "km|kms|kilometer|kilometers|kilometre|kilometres|chilometro|chilometri|kilometro|kilometri", "mi m ft nmi"},
    {"in", Length, "in", 0.0254, 0, "in|inch|inches|pollice|pollici|\"", "cm mm ft"},
    {"ft", Length, "ft", 0.3048, 0, "ft|foot|feet|piede|piedi|'", "m cm in yd"},
    {"yd", Length, "yd", 0.9144, 0, "yd|yds|yard|yards|iarda|iarde", "m ft"},
    {"mi", Length, "mi", 1609.344, 0, "mi|mile|miles|miglio|miglia", "km m ft"},
    {"nmi", Length, "nmi", 1852, 0, "nmi|nautical mile|nautical miles|miglio nautico|miglia nautiche|miglio marino|miglia marine", "km mi"},
    {"ly", Length, "ly", 9.4607304725808e15, 0, "ly|light year|light years|lightyear|lightyears|anno luce|anni luce", "km au"},
    {"au", Length, "au", 1.495978707e11, 0, "au|astronomical unit|astronomical units|unità astronomica|unità astronomiche", "km ly"},

    {"mm2", Area, "mm²", 1e-6, 0, "mm2|mm²|mmq|square millimeters|millimetri quadrati", "cm2"},
    {"cm2", Area, "cm²", 1e-4, 0, "cm2|cm²|cmq|square centimeter|square centimeters|centimetro quadrato|centimetri quadrati|sq cm", "in2 m2"},
    {"m2", Area, "m²", 1, 0, "m2|m²|mq|sqm|sq m|square meter|square meters|square metre|square metres|metro quadro|metri quadri|metro quadrato|metri quadrati", "ft2 ha cm2"},
    {"ha", Area, "ha", 1e4, 0, "ha|hectare|hectares|ettaro|ettari", "ac m2"},
    {"km2", Area, "km²", 1e6, 0, "km2|km²|kmq|sq km|square kilometer|square kilometers|chilometro quadrato|chilometri quadrati", "mi2 ha"},
    {"in2", Area, "in²", 0.00064516, 0, "in2|in²|sq in|square inch|square inches|pollici quadrati", "cm2"},
    {"ft2", Area, "ft²", 0.09290304, 0, "ft2|ft²|sqft|sq ft|square foot|square feet|piede quadrato|piedi quadrati", "m2"},
    {"mi2", Area, "mi²", 2589988.110336, 0, "mi2|mi²|sq mi|square mile|square miles|miglia quadrate", "km2"},
    {"ac", Area, "ac", 4046.8564224, 0, "ac|acre|acres|acro|acri", "ha m2"},

    // Volume, with the measures of the kitchen (US).
    {"ml", Volume, "mL", 1e-3, 0, "ml|milliliter|milliliters|millilitre|millilitres|millilitro|millilitri", "floz tsp tbsp cup l"},
    {"cl", Volume, "cL", 1e-2, 0, "cl|centiliter|centiliters|centilitro|centilitri", "ml floz"},
    {"dl", Volume, "dL", 0.1, 0, "dl|deciliter|deciliters|decilitro|decilitri", "ml cup"},
    {"l", Volume, "L", 1, 0, "l|lt|liter|liters|litre|litres|litro|litri", "gal ml cup qt"},
    {"m3", Volume, "m³", 1000, 0, "m3|m³|mc|cubic meter|cubic meters|cubic metre|cubic metres|metro cubo|metri cubi", "l ft3"},
    {"cm3", Volume, "cm³", 1e-3, 0, "cm3|cm³|cc|cubic centimeter|cubic centimeters|centimetri cubi", "ml in3"},
    {"in3", Volume, "in³", 0.016387064, 0, "in3|in³|cubic inch|cubic inches|pollici cubi", "cm3"},
    {"ft3", Volume, "ft³", 28.316846592, 0, "ft3|ft³|cubic foot|cubic feet|piedi cubi", "l m3"},
    {"tsp", Volume, "tsp", 0.00492892159375, 0, "tsp|teaspoon|teaspoons|cucchiaino|cucchiaini", "ml tbsp"},
    {"tbsp", Volume, "tbsp", 0.01478676478125, 0, "tbsp|tablespoon|tablespoons|cucchiaio|cucchiai", "ml tsp cup"},
    {"cup", Volume, "cup", 0.2365882365, 0, "cup|cups|tazza|tazze", "ml tbsp floz l"},
    {"floz", Volume, "fl oz", 0.0295735295625, 0, "fl oz|floz|fluid ounce|fluid ounces|oncia liquida|once liquide|oz|ounce|ounces|oncia|once", "ml cup"},
    {"pint", Volume, "pt", 0.473176473, 0, "pt|pint|pints|pinta|pinte", "ml l cup"},
    {"qt", Volume, "qt", 0.946352946, 0, "qt|quart|quarts|quarto di gallone|quarti di gallone", "l cup"},
    {"gal", Volume, "gal", 3.785411784, 0, "gal|gallon|gallons|gallone|galloni", "l qt"},
    {"ukgal", Volume, "gal (UK)", 4.54609, 0, "uk gal|uk gallon|uk gallons|imperial gallon|imperial gallons|gallone imperiale|galloni imperiali", "l gal"},

    {"ug", Mass, "µg", 1e-9, 0, "µg|ug|mcg|microgram|micrograms|microgrammo|microgrammi", "mg"},
    {"mg", Mass, "mg", 1e-6, 0, "mg|milligram|milligrams|milligrammo|milligrammi", "g"},
    {"g", Mass, "g", 1e-3, 0, "g|gr|gram|grams|grammo|grammi", "oz kg lb mg"},
    {"hg", Mass, "hg", 0.1, 0, "hg|etto|etti|hectogram|hectograms", "g oz"},
    {"kg", Mass, "kg", 1, 0, "kg|kgs|kilo|kilos|kilogram|kilograms|chilo|chili|chilogrammo|chilogrammi|kilogrammo|kilogrammi", "lb g oz st"},
    {"q", Mass, "q", 100, 0, "quintal|quintals|quintale|quintali", "kg"},
    {"t", Mass, "t", 1000, 0, "t|ton|tons|tonne|tonnes|tonnellata|tonnellate", "kg lb"},
    {"oz", Mass, "oz", 0.028349523125, 0, "oz|ounce|ounces|oncia|once", "g lb"},
    {"lb", Mass, "lb", 0.45359237, 0, "lb|lbs|pound|pounds|libbra|libbre", "kg g oz"},
    {"st", Mass, "st", 6.35029318, 0, "st|stone|stones", "kg lb"},
    {"ct", Mass, "ct", 2e-4, 0, "ct|carat|carats|carato|carati", "g mg"},

    {"c", Temperature, "°C", 1, 273.15, "c|°c|° c|celsius|centigradi|centigrade|degrees celsius|degrees c|gradi celsius|gradi centigradi|gradi c|gradi|degrees|°", "f k"},
    {"f", Temperature, "°F", 5.0 / 9.0, 459.67, "f|°f|° f|fahrenheit|degrees fahrenheit|degrees f|gradi fahrenheit|gradi f|gradi|degrees|°", "c k"},
    {"k", Temperature, "K", 1, 0, "k|kelvin|°k", "c f"},

    {"mps", Speed, "m/s", 1, 0, "m/s|mps|meters per second|metres per second|metri al secondo", "kmh mph"},
    {"kmh", Speed, "km/h", 1 / 3.6, 0, "km/h|kmh|kph|kilometers per hour|kilometres per hour|chilometri orari|chilometri all'ora|km all'ora", "mph mps kn"},
    {"mph", Speed, "mph", 0.44704, 0, "mph|mi/h|miles per hour|miglia orarie|miglia all'ora", "kmh mps kn"},
    {"fps", Speed, "ft/s", 0.3048, 0, "ft/s|feet per second|piedi al secondo", "mps kmh"},
    {"kn", Speed, "kn", 1852.0 / 3600.0, 0, "kn|kt|kts|knot|knots|nodo|nodi", "kmh mph"},
    {"mach", Speed, "Mach", 340.29, 0, "mach", "kmh mph"},

    {"ns", Time, "ns", 1e-9, 0, "ns|nanosecond|nanoseconds|nanosecondo|nanosecondi", "us ms"},
    {"us", Time, "µs", 1e-6, 0, "µs|microsecond|microseconds|microsecondo|microsecondi", "ms ns"},
    {"ms", Time, "ms", 1e-3, 0, "ms|millisecond|milliseconds|millisecondo|millisecondi", "s"},
    {"s", Time, "s", 1, 0, "s|sec|secs|second|seconds|secondo|secondi", "min h ms"},
    {"min", Time, "min", 60, 0, "min|mins|minute|minutes|minuto|minuti", "s h"},
    {"h", Time, "h", 3600, 0, "h|hr|hrs|hour|hours|ora|ore", "min s day"},
    {"day", Time, "day", 86400, 0, "day|days|giorno|giorni", "h min week"},
    {"week", Time, "week", 604800, 0, "week|weeks|settimana|settimane", "day h"},
    {"month", Time, "month", 2629746, 0, "month|months|mese|mesi", "day week"},
    {"year", Time, "year", 31556952, 0, "year|years|yr|yrs|anno|anni", "day month week h"},

    {"bit", Data, "bit", 0.125, 0, "bit|bits", "byte"},
    {"byte", Data, "B", 1, 0, "b|byte|bytes", "bit kb kib"},
    {"kb", Data, "kB", 1e3, 0, "kb|kilobyte|kilobytes", "kib byte mb"},
    {"mb", Data, "MB", 1e6, 0, "mb|megabyte|megabytes|mega", "mib kb gb"},
    {"gb", Data, "GB", 1e9, 0, "gb|gigabyte|gigabytes|giga", "gib mb tb"},
    {"tb", Data, "TB", 1e12, 0, "tb|terabyte|terabytes|tera", "tib gb"},
    {"pb", Data, "PB", 1e15, 0, "pb|petabyte|petabytes", "tb pib"},
    {"kib", Data, "KiB", 1024.0, 0, "kib|kibibyte|kibibytes", "kb byte"},
    {"mib", Data, "MiB", 1048576.0, 0, "mib|mebibyte|mebibytes", "mb kib"},
    {"gib", Data, "GiB", 1073741824.0, 0, "gib|gibibyte|gibibytes", "gb mib"},
    {"tib", Data, "TiB", 1099511627776.0, 0, "tib|tebibyte|tebibytes", "tb gib"},
    {"pib", Data, "PiB", 1125899906842624.0, 0, "pib|pebibyte|pebibytes", "pb tib"},
    {"kbit", Data, "kbit", 125.0, 0, "=Kb|kbit|kbits|kilobit|kilobits", "kb"},
    {"mbit", Data, "Mbit", 125e3, 0, "=Mb|mbit|mbits|megabit|megabits", "mb kb"},
    {"gbit", Data, "Gbit", 125e6, 0, "=Gb|gbit|gbits|gigabit|gigabits", "gb mb"},
    {"tbit", Data, "Tbit", 125e9, 0, "=Tb|tbit|tbits|terabit|terabits", "tb gb"},

    {"kbps", DataRate, "kbit/s", 125.0, 0, "kbps|kbit/s", "kBs mbps"},
    {"mbps", DataRate, "Mbit/s", 125e3, 0, "mbps|mbit/s", "MBs gbps"},
    {"gbps", DataRate, "Gbit/s", 125e6, 0, "gbps|gbit/s", "MBs mbps"},
    {"kBs", DataRate, "kB/s", 1e3, 0, "kb/s", "kbps MBs"},
    {"MBs", DataRate, "MB/s", 1e6, 0, "mb/s", "mbps kBs"},
    {"GBs", DataRate, "GB/s", 1e9, 0, "gb/s", "gbps MBs"},

    {"pa", Pressure, "Pa", 1, 0, "pa|pascal|pascals", "kpa bar"},
    {"hpa", Pressure, "hPa", 100, 0, "hpa|hectopascal|ettopascal|mbar|millibar", "mmhg bar atm"},
    {"kpa", Pressure, "kPa", 1000, 0, "kpa|kilopascal", "psi bar"},
    {"mpa", Pressure, "MPa", 1e6, 0, "=MPa|mpa|megapascal", "bar psi"},
    {"bar", Pressure, "bar", 1e5, 0, "bar|bars", "psi atm kpa"},
    {"psi", Pressure, "psi", 6894.757293168, 0, "psi", "bar kpa atm"},
    {"atm", Pressure, "atm", 101325, 0, "atm|atmosphere|atmospheres|atmosfera|atmosfere", "bar psi hpa"},
    {"mmhg", Pressure, "mmHg", 133.322387415, 0, "mmhg|torr", "hpa kpa"},
    {"inhg", Pressure, "inHg", 3386.389, 0, "inhg", "hpa mmhg"},

    {"j", Energy, "J", 1, 0, "j|joule|joules", "cal kj"},
    {"kj", Energy, "kJ", 1000, 0, "kj|kilojoule|kilojoules|chilojoule", "kcal j"},
    {"mj", Energy, "MJ", 1e6, 0, "=MJ|mj|megajoule|megajoules", "kwh kcal"},
    {"cal", Energy, "cal", 4.184, 0, "cal|calorie|calories|caloria", "j kcal"},
    {"kcal", Energy, "kcal", 4184, 0, "kcal|kilocalorie|kilocalories|chilocaloria|chilocalorie|calorie", "kj wh"},
    {"wh", Energy, "Wh", 3600, 0, "wh|watt hour|watt hours|wattora", "kj kcal"},
    {"kwh", Energy, "kWh", 3.6e6, 0, "kwh|kilowatt hour|kilowatt hours|chilowattora|kilowattora", "mj kcal"},
    {"btu", Energy, "BTU", 1055.05585262, 0, "btu", "kj kcal wh"},
    {"ev", Energy, "eV", 1.602176634e-19, 0, "ev|electronvolt|electronvolts|elettronvolt", "j"},

    {"mw", Power, "mW", 1e-3, 0, "=mW|milliwatt|milliwatts", "w"},
    {"w", Power, "W", 1, 0, "w|watt|watts", "kw hp"},
    {"kw", Power, "kW", 1000, 0, "kw|kilowatt|kilowatts|chilowatt", "cv hp w"},
    {"bigmw", Power, "MW", 1e6, 0, "=MW|mw|megawatt|megawatts", "kw hp"},
    {"hp", Power, "hp", 745.69987158227, 0, "hp|horsepower", "kw cv"},
    {"cv", Power, "CV", 735.49875, 0, "cv|ps|cavalli|cavallo|cavalli vapore", "kw hp"},

    {"deg", Angle, "°", pi / 180, 0, "deg|degree|degrees|grado|gradi|°", "rad"},
    {"rad", Angle, "rad", 1, 0, "rad|radian|radians|radiante|radianti", "deg turn"},
    {"gon", Angle, "gon", pi / 200, 0, "gon|grad|gradian|gradians", "deg rad"},
    {"turn", Angle, "turn", 2 * pi, 0, "turn|turns|giro|giri", "deg rad"},

    {"l100", Fuel, "L/100 km", 1, 0, "l/100km|l/100 km|l per 100 km|litri per 100 km|litri ogni 100 km|liters per 100 km|litres per 100 km", "kml mpg ukmpg"},
    {"kml", Fuel, "km/L", -100, 0, "km/l|kml|km al litro|chilometri al litro|km per liter|km per litre", "l100 mpg"},
    {"mpg", Fuel, "mpg (US)", -235.214583333, 0, "mpg|us mpg|miles per gallon|miglia per gallone", "l100 kml ukmpg"},
    {"ukmpg", Fuel, "mpg (UK)", -282.480936332, 0, "uk mpg|mpg uk|imperial mpg", "l100 kml mpg"},

    {"hz", Frequency, "Hz", 1, 0, "hz|hertz", "khz rpm"},
    {"khz", Frequency, "kHz", 1e3, 0, "khz|kilohertz|chilohertz", "hz mhz"},
    {"mhz", Frequency, "MHz", 1e6, 0, "mhz|megahertz", "ghz khz"},
    {"ghz", Frequency, "GHz", 1e9, 0, "ghz|gigahertz", "mhz"},
    {"rpm", Frequency, "rpm", 1.0 / 60.0, 0, "rpm|giri al minuto", "hz"},
};

struct Names {
    QHash<QString, QList<const Unit *>> exact;
    QHash<QString, QList<const Unit *>> folded;
};

const Names &names()
{
    static const Names table = [] {
        Names result;
        for (const Unit &unit : units) {
            const QStringList list = QString::fromUtf8(unit.names).split(u'|');
            for (const QString &name : list) {
                if (name.startsWith(u'=')) {
                    result.exact[name.mid(1)].append(&unit);
                } else {
                    result.folded[name].append(&unit);
                }
            }
        }
        return result;
    }();
    return table;
}

QList<const Unit *> lookup(const QString &name)
{
    const auto exact = names().exact.constFind(name);
    return exact != names().exact.constEnd() ? *exact : names().folded.value(name.toLower());
}

const Unit *byId(const QString &id)
{
    for (const Unit &unit : units) {
        if (id == QLatin1StringView(unit.id)) {
            return &unit;
        }
    }
    return nullptr;
}

struct Found {
    QList<const Unit *> units;
    int length = 0;
};

// The longest unit name the text starts with, ending at a word's end.
Found leadingUnit(const QString &text)
{
    for (int length = std::min<int>(text.size(), 28); length > 0; --length) {
        if (length < text.size()) {
            const QChar next = text.at(length);
            const QChar last = text.at(length - 1);
            if (!next.isSpace() && !(last.isLetter() && next.isDigit()) && next != u'=') {
                continue;
            }
        }
        const QList<const Unit *> found = lookup(text.left(length));
        if (!found.isEmpty()) {
            return {found, length};
        }
    }
    return {};
}

bool startsAUnit(const QString &prefix)
{
    const QString folded = prefix.toLower();
    for (auto it = names().folded.keyBegin(); it != names().folded.keyEnd(); ++it) {
        if (it->startsWith(folded)) {
            return true;
        }
    }
    return false;
}

double toBase(const Unit &unit, double value)
{
    if (unit.factor < 0) {
        return -unit.factor / value;
    }
    return (value + unit.offset) * unit.factor;
}

double fromBase(const Unit &unit, double base)
{
    if (unit.factor < 0) {
        return -unit.factor / base;
    }
    return base / unit.factor - unit.offset;
}

QString quantity(double value, const Unit &unit, const QLocale &locale)
{
    // Temperatures lose the noise of their offsets.
    if (unit.category == Temperature && std::abs(value) < 1e-9) {
        value = 0;
    }
    const QString number = SpotlightMath::format(value, locale, 8);
    const QString id = QString::fromLatin1(unit.id);
    const int plural = value == 1 ? 1 : 2;
    if (id == u"day"_s) return i18ncp("@info a duration; %2 is the number", "%2 day", "%2 days", plural, number);
    if (id == u"week"_s) return i18ncp("@info a duration; %2 is the number", "%2 week", "%2 weeks", plural, number);
    if (id == u"month"_s) return i18ncp("@info a duration; %2 is the number", "%2 month", "%2 months", plural, number);
    if (id == u"year"_s) return i18ncp("@info a duration; %2 is the number", "%2 year", "%2 years", plural, number);
    if (id == u"cup"_s) return i18ncp("@info a cooking measure; %2 is the number", "%2 cup", "%2 cups", plural, number);
    if (id == u"tbsp"_s) return i18nc("@info a cooking measure, tablespoon", "%1 tbsp", number);
    if (id == u"tsp"_s) return i18nc("@info a cooking measure, teaspoon", "%1 tsp", number);
    const QString symbol = QString::fromUtf8(unit.symbol);
    return symbol == u"°"_s ? QString(number + symbol) : QString(number + u' ' + symbol);
}

QString categoryName(Category category)
{
    switch (category) {
    case Length: return i18nc("@title kind of conversion", "Length");
    case Area: return i18nc("@title kind of conversion", "Area");
    case Volume: return i18nc("@title kind of conversion", "Volume");
    case Mass: return i18nc("@title kind of conversion", "Weight");
    case Temperature: return i18nc("@title kind of conversion", "Temperature");
    case Speed: return i18nc("@title kind of conversion", "Speed");
    case Time: return i18nc("@title kind of conversion", "Duration");
    case Data: return i18nc("@title kind of conversion", "Data Size");
    case DataRate: return i18nc("@title kind of conversion", "Data Speed");
    case Pressure: return i18nc("@title kind of conversion", "Pressure");
    case Energy: return i18nc("@title kind of conversion", "Energy");
    case Power: return i18nc("@title kind of conversion", "Power");
    case Angle: return i18nc("@title kind of conversion", "Angle");
    case Fuel: return i18nc("@title kind of conversion", "Fuel Consumption");
    case Frequency: return i18nc("@title kind of conversion", "Frequency");
    }
    return {};
}

SpotlightAnswer build(double value, const QString &typed, const Unit &from, const Unit *target, const QLocale &locale)
{
    const double base = toBase(from, value);
    QList<const Unit *> shown;
    if (target) {
        shown.append(target);
    }
    const QStringList offers = QString::fromLatin1(from.offers).split(u' ');
    for (const QString &id : offers) {
        const Unit *unit = byId(id);
        if (unit && unit != target && unit != &from) {
            shown.append(unit);
        }
    }
    SpotlightAnswer answer;
    for (const Unit *unit : std::as_const(shown)) {
        const double converted = fromBase(*unit, base);
        if (!std::isfinite(converted)) {
            continue;
        }
        const QString text = quantity(converted, *unit, locale);
        const QString copy = SpotlightMath::plain(converted, locale, 8);
        if (answer.result.isEmpty()) {
            answer.result = text;
            answer.copy = copy;
            answer.title = categoryName(from.category);
            answer.detail = u"%1 → %2"_s.arg(typed.isEmpty() ? quantity(value, from, locale) : typed, QString::fromUtf8(unit->symbol));
        } else if (answer.alternatives.size() < 4) {
            answer.alternatives.append({text, copy});
        }
    }
    return answer;
}

// What comes after the quantity: nothing, or the unit asked for.
SpotlightAnswer
target(double value, const QString &typed, const QList<const Unit *> &sources, QString rest, bool spaced, int nameLength, const QLocale &locale)
{
    rest = rest.trimmed();
    static const QRegularExpression connector(u"^(?:(?:in|to|into|a|as|come)(?=\\s|$)|=|->|→)\\s*"_s, QRegularExpression::CaseInsensitiveOption);
    const auto joined = connector.match(rest);
    bool direct = false;
    if (joined.hasMatch()) {
        rest = rest.mid(joined.capturedLength());
    } else if (rest == u"i"_s || rest == u"t"_s || rest == u"int"_s) {
        // The connector is being typed: the quantity's answer stays.
        return build(value, typed, *sources.first(), nullptr, locale);
    } else if (!rest.isEmpty()) {
        // "10 in cm": "in" after a number is the connector too.
        direct = sources.first() == byId(u"in"_s);
        if (!direct) {
            return {};
        }
    }
    if (!rest.isEmpty()) {
        const Found wanted = leadingUnit(rest);
        if (wanted.length == rest.size()) {
            for (const Unit *from : sources) {
                for (const Unit *to : wanted.units) {
                    if (from->category == to->category) {
                        return build(value, typed, *from, to, locale);
                    }
                }
            }
            return {};
        }
        // A unit still being typed keeps the quantity's answer on screen.
        if (direct || !startsAUnit(rest)) {
            return {};
        }
    } else if (!joined.hasMatch() && !spaced && nameLength == 1) {
        // "3d", "4k", "5g" are names more often than quantities.
        return {};
    }
    // Kelvin is "k" only when a conversion is asked for.
    if (rest.isEmpty() && !joined.hasMatch() && sources.first() == byId(u"k"_s) && nameLength == 1) {
        return {};
    }
    return build(value, typed, *sources.first(), nullptr, locale);
}
}

namespace SpotlightUnits
{
SpotlightAnswer answer(const QString &query, const QLocale &locale)
{
    QString text = query.simplified();
    if (text.isEmpty() || text.size() > 120) {
        return {};
    }
    static const QRegularExpression lead(u"^(?:convert |converti |what is |what's |quanto fa |quanto è |quanto sono )"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression tail(u"\\s*\\?+$"_s);
    text.remove(lead);
    text.remove(tail);

    // "how many feet in a mile", "quanti minuti in 2 ore".
    static const QRegularExpression howMany(u"^(?:how many|how much|quanti|quante)\\s+(.+?)\\s+(?:(?:are )?(?:there )?in|is|are|(?:ci )?sono in|fanno)\\s+(.+)$"_s,
                                            QRegularExpression::CaseInsensitiveOption);
    if (const auto match = howMany.match(text); match.hasMatch()) {
        QString source = match.captured(2);
        static const QRegularExpression article(u"^(?:a|an|one|un|uno|una|un')\\s*(?=\\p{L})"_s, QRegularExpression::CaseInsensitiveOption);
        source.replace(article, u"1 "_s);
        text = source + u" = "_s + match.captured(1);
    }

    // The value ends where a unit's name starts; the value may be a sum.
    for (int at = 1; at < text.size(); ++at) {
        const QChar c = text.at(at);
        const QChar before = text.at(at - 1);
        const bool boundary = !c.isSpace() && (before.isSpace() || before.isDigit() || before == u')') && !c.isDigit();
        if (!boundary) {
            continue;
        }
        Found found = leadingUnit(text.mid(at));
        if (!found.length) {
            continue;
        }
        const auto value = SpotlightMath::evaluate(text.left(at).trimmed(), locale);
        if (!value || value->partial) {
            continue;
        }
        double number = value->number;
        QString rest = text.mid(at + found.length);
        const QString name = text.mid(at, found.length);
        QString typed;
        // Quantities in two parts: "5 ft 3 in", "1 h 30 min".
        static const QRegularExpression part(u"^\\s*(\\d+(?:[.,]\\d+)?)\\s*(?=\\D)"_s);
        if (const auto match = part.match(rest); match.hasMatch()) {
            const Found second = leadingUnit(rest.mid(match.capturedLength()));
            const auto more = SpotlightMath::parseNumber(match.captured(1), locale);
            if (second.length && more) {
                for (const Unit *first : std::as_const(found.units)) {
                    for (const Unit *next : second.units) {
                        if (typed.isEmpty() && first->category == next->category && first->category != Temperature && first->factor > next->factor
                            && next->factor > 0) {
                            typed = quantity(number, *first, locale) + u' ' + quantity(*more, *next, locale);
                            number += *more * next->factor / first->factor;
                            rest = rest.mid(match.capturedLength() + second.length);
                            found.units = {first};
                        }
                    }
                }
            }
        }
        const SpotlightAnswer result = target(number, typed, found.units, rest, before.isSpace(), name.size(), locale);
        if (result.isValid()) {
            return result;
        }
    }
    return {};
}
}
