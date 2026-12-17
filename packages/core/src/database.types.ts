export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  graphql_public: {
    Tables: {
      [_ in never]: never
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      graphql: {
        Args: {
          extensions?: Json
          operationName?: string
          query?: string
          variables?: Json
        }
        Returns: Json
      }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
  public: {
    Tables: {
      abrechnungsmonate: {
        Row: {
          abgerechnet_am: string
          entnahmen: number
          forderungen: number
          monat: string
          summe_cent: number
        }
        Insert: {
          abgerechnet_am?: string
          entnahmen?: number
          forderungen?: number
          monat: string
          summe_cent?: number
        }
        Update: {
          abgerechnet_am?: string
          entnahmen?: number
          forderungen?: number
          monat?: string
          summe_cent?: number
        }
        Relationships: []
      }
      anmeldungen: {
        Row: {
          abgemeldet_am: string | null
          angelegt_von: string | null
          angemeldet_am: string
          begleitpersonen: number
          bemerkung: string | null
          bestaetigt_am: string | null
          bestaetigt_von: string | null
          geaendert_am: string
          id: string
          person_id: string
          stand: Database["public"]["Enums"]["anmeldestand"]
          stunden: number | null
          veranstaltung_id: string
          wartend_seit: string | null
        }
        Insert: {
          abgemeldet_am?: string | null
          angelegt_von?: string | null
          angemeldet_am?: string
          begleitpersonen?: number
          bemerkung?: string | null
          bestaetigt_am?: string | null
          bestaetigt_von?: string | null
          geaendert_am?: string
          id?: string
          person_id: string
          stand?: Database["public"]["Enums"]["anmeldestand"]
          stunden?: number | null
          veranstaltung_id: string
          wartend_seit?: string | null
        }
        Update: {
          abgemeldet_am?: string | null
          angelegt_von?: string | null
          angemeldet_am?: string
          begleitpersonen?: number
          bemerkung?: string | null
          bestaetigt_am?: string | null
          bestaetigt_von?: string | null
          geaendert_am?: string
          id?: string
          person_id?: string
          stand?: Database["public"]["Enums"]["anmeldestand"]
          stunden?: number | null
          veranstaltung_id?: string
          wartend_seit?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "anmeldungen_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "anmeldungen_bestaetigt_von_fkey"
            columns: ["bestaetigt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "anmeldungen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "anmeldungen_veranstaltung_id_fkey"
            columns: ["veranstaltung_id"]
            isOneToOne: false
            referencedRelation: "veranstaltungen"
            referencedColumns: ["id"]
          },
        ]
      }
      antragspersonen: {
        Row: {
          angelegt_am: string
          anrede: Database["public"]["Enums"]["anrede"] | null
          antrag_id: string
          email: string | null
          entschieden_am: string | null
          entschieden_von: string | null
          geburtsdatum: string | null
          geschlecht: Database["public"]["Enums"]["geschlecht"] | null
          gewuenschte_beitragsart_id: string | null
          hinweis: string | null
          id: string
          ist_antragsteller: boolean
          land: string | null
          mitgliedschaft_id: string | null
          mobil: string | null
          moegliches_duplikat: boolean
          nachname: string
          ort: string | null
          person_id: string | null
          plz: string | null
          stand: Database["public"]["Enums"]["antragsstand"]
          strasse: string | null
          telefon: string | null
          titel: string | null
          vorname: string
          wird_mitglied: boolean
        }
        Insert: {
          angelegt_am?: string
          anrede?: Database["public"]["Enums"]["anrede"] | null
          antrag_id: string
          email?: string | null
          entschieden_am?: string | null
          entschieden_von?: string | null
          geburtsdatum?: string | null
          geschlecht?: Database["public"]["Enums"]["geschlecht"] | null
          gewuenschte_beitragsart_id?: string | null
          hinweis?: string | null
          id?: string
          ist_antragsteller?: boolean
          land?: string | null
          mitgliedschaft_id?: string | null
          mobil?: string | null
          moegliches_duplikat?: boolean
          nachname: string
          ort?: string | null
          person_id?: string | null
          plz?: string | null
          stand?: Database["public"]["Enums"]["antragsstand"]
          strasse?: string | null
          telefon?: string | null
          titel?: string | null
          vorname: string
          wird_mitglied?: boolean
        }
        Update: {
          angelegt_am?: string
          anrede?: Database["public"]["Enums"]["anrede"] | null
          antrag_id?: string
          email?: string | null
          entschieden_am?: string | null
          entschieden_von?: string | null
          geburtsdatum?: string | null
          geschlecht?: Database["public"]["Enums"]["geschlecht"] | null
          gewuenschte_beitragsart_id?: string | null
          hinweis?: string | null
          id?: string
          ist_antragsteller?: boolean
          land?: string | null
          mitgliedschaft_id?: string | null
          mobil?: string | null
          moegliches_duplikat?: boolean
          nachname?: string
          ort?: string | null
          person_id?: string | null
          plz?: string | null
          stand?: Database["public"]["Enums"]["antragsstand"]
          strasse?: string | null
          telefon?: string | null
          titel?: string | null
          vorname?: string
          wird_mitglied?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "antragspersonen_antrag_id_fkey"
            columns: ["antrag_id"]
            isOneToOne: false
            referencedRelation: "mitgliedsantraege"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "antragspersonen_entschieden_von_fkey"
            columns: ["entschieden_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "antragspersonen_gewuenschte_beitragsart_id_fkey"
            columns: ["gewuenschte_beitragsart_id"]
            isOneToOne: false
            referencedRelation: "beitragsarten"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "antragspersonen_mitgliedschaft_id_fkey"
            columns: ["mitgliedschaft_id"]
            isOneToOne: false
            referencedRelation: "mitgliedschaften"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "antragspersonen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      arbeitsdienst_abrechnungen: {
        Row: {
          abgerechnet_am: string
          abgerechnet_von: string | null
          betrag_cent: number
          forderung_id: string | null
          ist: number
          jahr: number
          person_id: string
          soll: number
          stundensatz_cent: number
        }
        Insert: {
          abgerechnet_am?: string
          abgerechnet_von?: string | null
          betrag_cent: number
          forderung_id?: string | null
          ist: number
          jahr: number
          person_id: string
          soll: number
          stundensatz_cent: number
        }
        Update: {
          abgerechnet_am?: string
          abgerechnet_von?: string | null
          betrag_cent?: number
          forderung_id?: string | null
          ist?: number
          jahr?: number
          person_id?: string
          soll?: number
          stundensatz_cent?: number
        }
        Relationships: [
          {
            foreignKeyName: "arbeitsdienst_abrechnungen_abgerechnet_von_fkey"
            columns: ["abgerechnet_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "arbeitsdienst_abrechnungen_forderung_id_fkey"
            columns: ["forderung_id"]
            isOneToOne: false
            referencedRelation: "forderungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "arbeitsdienst_abrechnungen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      arbeitsdienst_regeln: {
        Row: {
          angelegt_am: string
          beitragsart_id: string
          gueltig_ab_jahr: number
          pflichtstunden: number
          pflichtstunden_erstes_jahr: number
        }
        Insert: {
          angelegt_am?: string
          beitragsart_id: string
          gueltig_ab_jahr: number
          pflichtstunden: number
          pflichtstunden_erstes_jahr: number
        }
        Update: {
          angelegt_am?: string
          beitragsart_id?: string
          gueltig_ab_jahr?: number
          pflichtstunden?: number
          pflichtstunden_erstes_jahr?: number
        }
        Relationships: [
          {
            foreignKeyName: "arbeitsdienst_regeln_beitragsart_id_fkey"
            columns: ["beitragsart_id"]
            isOneToOne: false
            referencedRelation: "beitragsarten"
            referencedColumns: ["id"]
          },
        ]
      }
      arbeitsstunden: {
        Row: {
          angelegt_am: string
          anmeldung_id: string | null
          beschreibung: string | null
          eingetragen_von: string | null
          id: string
          person_id: string
          stunden: number
          tag: string
        }
        Insert: {
          angelegt_am?: string
          anmeldung_id?: string | null
          beschreibung?: string | null
          eingetragen_von?: string | null
          id?: string
          person_id: string
          stunden: number
          tag: string
        }
        Update: {
          angelegt_am?: string
          anmeldung_id?: string | null
          beschreibung?: string | null
          eingetragen_von?: string | null
          id?: string
          person_id?: string
          stunden?: number
          tag?: string
        }
        Relationships: [
          {
            foreignKeyName: "arbeitsstunden_anmeldung_id_fkey"
            columns: ["anmeldung_id"]
            isOneToOne: true
            referencedRelation: "anmeldungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "arbeitsstunden_eingetragen_von_fkey"
            columns: ["eingetragen_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "arbeitsstunden_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      bankverbindungen: {
        Row: {
          aktiv: boolean
          angelegt_am: string
          angelegt_von: string | null
          bank_name: string | null
          iban_ende: string | null
          iban_fingerabdruck: string | null
          iban_verschluesselt: string | null
          id: string
          inhaber: string | null
          person_id: string
        }
        Insert: {
          aktiv?: boolean
          angelegt_am?: string
          angelegt_von?: string | null
          bank_name?: string | null
          iban_ende?: string | null
          iban_fingerabdruck?: string | null
          iban_verschluesselt?: string | null
          id?: string
          inhaber?: string | null
          person_id: string
        }
        Update: {
          aktiv?: boolean
          angelegt_am?: string
          angelegt_von?: string | null
          bank_name?: string | null
          iban_ende?: string | null
          iban_fingerabdruck?: string | null
          iban_verschluesselt?: string | null
          id?: string
          inhaber?: string | null
          person_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "bankverbindungen_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bankverbindungen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      beitragsarten: {
        Row: {
          aktiv: boolean
          alter_hoechstens: number | null
          angelegt_am: string
          beschreibung: string | null
          code: string
          geaendert_am: string
          gemeinschaft: Database["public"]["Enums"]["gemeinschaftsart"]
          id: string
          im_antrag: boolean
          laufzeit_jahre: number | null
          nachfolge_id: string | null
          name: string
          reihenfolge: number
        }
        Insert: {
          aktiv?: boolean
          alter_hoechstens?: number | null
          angelegt_am?: string
          beschreibung?: string | null
          code: string
          geaendert_am?: string
          gemeinschaft?: Database["public"]["Enums"]["gemeinschaftsart"]
          id?: string
          im_antrag?: boolean
          laufzeit_jahre?: number | null
          nachfolge_id?: string | null
          name: string
          reihenfolge?: number
        }
        Update: {
          aktiv?: boolean
          alter_hoechstens?: number | null
          angelegt_am?: string
          beschreibung?: string | null
          code?: string
          geaendert_am?: string
          gemeinschaft?: Database["public"]["Enums"]["gemeinschaftsart"]
          id?: string
          im_antrag?: boolean
          laufzeit_jahre?: number | null
          nachfolge_id?: string | null
          name?: string
          reihenfolge?: number
        }
        Relationships: [
          {
            foreignKeyName: "beitragsarten_nachfolge_id_fkey"
            columns: ["nachfolge_id"]
            isOneToOne: false
            referencedRelation: "beitragsarten"
            referencedColumns: ["id"]
          },
        ]
      }
      beitragsgemeinschaften: {
        Row: {
          angelegt_am: string
          angelegt_von: string | null
          art: Database["public"]["Enums"]["gemeinschaftsart"]
          aufgeloest_am: string | null
          id: string
        }
        Insert: {
          angelegt_am?: string
          angelegt_von?: string | null
          art: Database["public"]["Enums"]["gemeinschaftsart"]
          aufgeloest_am?: string | null
          id?: string
        }
        Update: {
          angelegt_am?: string
          angelegt_von?: string | null
          art?: Database["public"]["Enums"]["gemeinschaftsart"]
          aufgeloest_am?: string | null
          id?: string
        }
        Relationships: [
          {
            foreignKeyName: "beitragsgemeinschaften_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      beitragspreise: {
        Row: {
          angelegt_am: string
          beitragsart_id: string
          betrag_cent: number
          gueltig_ab_jahr: number
        }
        Insert: {
          angelegt_am?: string
          beitragsart_id: string
          betrag_cent: number
          gueltig_ab_jahr: number
        }
        Update: {
          angelegt_am?: string
          beitragsart_id?: string
          betrag_cent?: number
          gueltig_ab_jahr?: number
        }
        Relationships: [
          {
            foreignKeyName: "beitragspreise_beitragsart_id_fkey"
            columns: ["beitragsart_id"]
            isOneToOne: false
            referencedRelation: "beitragsarten"
            referencedColumns: ["id"]
          },
        ]
      }
      beitragsstaffeln: {
        Row: {
          angelegt_am: string
          anteil_prozent: number
          beitragsart_id: string
          id: string
          monat_bis: number
          monat_von: number
        }
        Insert: {
          angelegt_am?: string
          anteil_prozent: number
          beitragsart_id: string
          id?: string
          monat_bis: number
          monat_von: number
        }
        Update: {
          angelegt_am?: string
          anteil_prozent?: number
          beitragsart_id?: string
          id?: string
          monat_bis?: number
          monat_von?: number
        }
        Relationships: [
          {
            foreignKeyName: "beitragsstaffeln_beitragsart_id_fkey"
            columns: ["beitragsart_id"]
            isOneToOne: false
            referencedRelation: "beitragsarten"
            referencedColumns: ["id"]
          },
        ]
      }
      beitragszuordnungen: {
        Row: {
          angelegt_am: string
          angelegt_von: string | null
          beitragsart_id: string
          berechnet_bis: string | null
          geaendert_am: string
          gueltig_ab: string
          gueltig_bis: string | null
          hinweis: string | null
          id: string
          mitgliedschaft_id: string
          wechsel_gemeldet_am: string | null
        }
        Insert: {
          angelegt_am?: string
          angelegt_von?: string | null
          beitragsart_id: string
          berechnet_bis?: string | null
          geaendert_am?: string
          gueltig_ab: string
          gueltig_bis?: string | null
          hinweis?: string | null
          id?: string
          mitgliedschaft_id: string
          wechsel_gemeldet_am?: string | null
        }
        Update: {
          angelegt_am?: string
          angelegt_von?: string | null
          beitragsart_id?: string
          berechnet_bis?: string | null
          geaendert_am?: string
          gueltig_ab?: string
          gueltig_bis?: string | null
          hinweis?: string | null
          id?: string
          mitgliedschaft_id?: string
          wechsel_gemeldet_am?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "beitragszuordnungen_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "beitragszuordnungen_beitragsart_id_fkey"
            columns: ["beitragsart_id"]
            isOneToOne: false
            referencedRelation: "beitragsarten"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "beitragszuordnungen_mitgliedschaft_id_fkey"
            columns: ["mitgliedschaft_id"]
            isOneToOne: false
            referencedRelation: "mitgliedschaften"
            referencedColumns: ["id"]
          },
        ]
      }
      belegungen: {
        Row: {
          angelegt_am: string
          angelegt_von: string | null
          belegungsart_id: string
          ebusy_id: number | null
          gastgebuehr_am: string | null
          id: string
          person_id: string | null
          platz_id: string
          serie_id: string | null
          sorte: Database["public"]["Enums"]["belegungssorte"]
          storniert_am: string | null
          storniert_von: string | null
          storno_grund: string | null
          suche_fuer: Database["public"]["Enums"]["geschlecht"] | null
          suche_lk_bis: number | null
          suche_lk_von: number | null
          sucht_mitspieler: boolean
          titel: string | null
          zeit: unknown
        }
        Insert: {
          angelegt_am?: string
          angelegt_von?: string | null
          belegungsart_id: string
          ebusy_id?: number | null
          gastgebuehr_am?: string | null
          id?: string
          person_id?: string | null
          platz_id: string
          serie_id?: string | null
          sorte: Database["public"]["Enums"]["belegungssorte"]
          storniert_am?: string | null
          storniert_von?: string | null
          storno_grund?: string | null
          suche_fuer?: Database["public"]["Enums"]["geschlecht"] | null
          suche_lk_bis?: number | null
          suche_lk_von?: number | null
          sucht_mitspieler?: boolean
          titel?: string | null
          zeit: unknown
        }
        Update: {
          angelegt_am?: string
          angelegt_von?: string | null
          belegungsart_id?: string
          ebusy_id?: number | null
          gastgebuehr_am?: string | null
          id?: string
          person_id?: string | null
          platz_id?: string
          serie_id?: string | null
          sorte?: Database["public"]["Enums"]["belegungssorte"]
          storniert_am?: string | null
          storniert_von?: string | null
          storno_grund?: string | null
          suche_fuer?: Database["public"]["Enums"]["geschlecht"] | null
          suche_lk_bis?: number | null
          suche_lk_von?: number | null
          sucht_mitspieler?: boolean
          titel?: string | null
          zeit?: unknown
        }
        Relationships: [
          {
            foreignKeyName: "belegungen_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "belegungen_art_sorte"
            columns: ["belegungsart_id", "sorte"]
            isOneToOne: false
            referencedRelation: "belegungsarten"
            referencedColumns: ["id", "sorte"]
          },
          {
            foreignKeyName: "belegungen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "belegungen_platz_id_fkey"
            columns: ["platz_id"]
            isOneToOne: false
            referencedRelation: "plaetze"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "belegungen_serie_id_fkey"
            columns: ["serie_id"]
            isOneToOne: false
            referencedRelation: "serien"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "belegungen_storniert_von_fkey"
            columns: ["storniert_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      belegungsarten: {
        Row: {
          aktiv: boolean
          angelegt_am: string
          dauer_minuten: number | null
          geaendert_am: string
          id: string
          max_spieler: number | null
          min_spieler: number | null
          mitspieler_pflicht: boolean | null
          name: string
          position: number
          schluessel: string
          sorte: Database["public"]["Enums"]["belegungssorte"]
          zaehlt_kontingent: boolean | null
        }
        Insert: {
          aktiv?: boolean
          angelegt_am?: string
          dauer_minuten?: number | null
          geaendert_am?: string
          id?: string
          max_spieler?: number | null
          min_spieler?: number | null
          mitspieler_pflicht?: boolean | null
          name: string
          position?: number
          schluessel: string
          sorte: Database["public"]["Enums"]["belegungssorte"]
          zaehlt_kontingent?: boolean | null
        }
        Update: {
          aktiv?: boolean
          angelegt_am?: string
          dauer_minuten?: number | null
          geaendert_am?: string
          id?: string
          max_spieler?: number | null
          min_spieler?: number | null
          mitspieler_pflicht?: boolean | null
          name?: string
          position?: number
          schluessel?: string
          sorte?: Database["public"]["Enums"]["belegungssorte"]
          zaehlt_kontingent?: boolean | null
        }
        Relationships: []
      }
      benachrichtigungen: {
        Row: {
          angelegt_am: string
          art: string
          belegung_id: string | null
          betrifft_id: string | null
          empfaenger_id: string
          gelesen_am: string | null
          gemailt_am: string | null
          gepusht_am: string | null
          id: string
          mail_verworfen_am: string | null
          push_verworfen_am: string | null
          text: string
          titel: string
          veranstaltung_id: string | null
        }
        Insert: {
          angelegt_am?: string
          art: string
          belegung_id?: string | null
          betrifft_id?: string | null
          empfaenger_id: string
          gelesen_am?: string | null
          gemailt_am?: string | null
          gepusht_am?: string | null
          id?: string
          mail_verworfen_am?: string | null
          push_verworfen_am?: string | null
          text: string
          titel: string
          veranstaltung_id?: string | null
        }
        Update: {
          angelegt_am?: string
          art?: string
          belegung_id?: string | null
          betrifft_id?: string | null
          empfaenger_id?: string
          gelesen_am?: string | null
          gemailt_am?: string | null
          gepusht_am?: string | null
          id?: string
          mail_verworfen_am?: string | null
          push_verworfen_am?: string | null
          text?: string
          titel?: string
          veranstaltung_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "benachrichtigungen_art_fkey"
            columns: ["art"]
            isOneToOne: false
            referencedRelation: "benachrichtigungsarten"
            referencedColumns: ["art"]
          },
          {
            foreignKeyName: "benachrichtigungen_belegung_id_fkey"
            columns: ["belegung_id"]
            isOneToOne: false
            referencedRelation: "belegungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "benachrichtigungen_betrifft_id_fkey"
            columns: ["betrifft_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "benachrichtigungen_empfaenger_id_fkey"
            columns: ["empfaenger_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "benachrichtigungen_veranstaltung_id_fkey"
            columns: ["veranstaltung_id"]
            isOneToOne: false
            referencedRelation: "veranstaltungen"
            referencedColumns: ["id"]
          },
        ]
      }
      benachrichtigungsarten: {
        Row: {
          art: string
          bezeichnung: string
          gruppe: string
          mail: boolean
          pflichtmail: boolean
          push: boolean
          rang: number
        }
        Insert: {
          art: string
          bezeichnung: string
          gruppe: string
          mail?: boolean
          pflichtmail?: boolean
          push?: boolean
          rang?: number
        }
        Update: {
          art?: string
          bezeichnung?: string
          gruppe?: string
          mail?: boolean
          pflichtmail?: boolean
          push?: boolean
          rang?: number
        }
        Relationships: []
      }
      einstellungen: {
        Row: {
          art: string
          beschreibung: string | null
          bezeichnung: string
          geaendert_am: string
          geaendert_von: string | null
          maximum: number | null
          minimum: number | null
          nur_verwaltung: boolean
          schluessel: string
          wert: Json
        }
        Insert: {
          art: string
          beschreibung?: string | null
          bezeichnung: string
          geaendert_am?: string
          geaendert_von?: string | null
          maximum?: number | null
          minimum?: number | null
          nur_verwaltung?: boolean
          schluessel: string
          wert: Json
        }
        Update: {
          art?: string
          beschreibung?: string | null
          bezeichnung?: string
          geaendert_am?: string
          geaendert_von?: string | null
          maximum?: number | null
          minimum?: number | null
          nur_verwaltung?: boolean
          schluessel?: string
          wert?: Json
        }
        Relationships: [
          {
            foreignKeyName: "einstellungen_geaendert_von_fkey"
            columns: ["geaendert_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      einzuege: {
        Row: {
          abbruch_grund: string | null
          abgebrochen_am: string | null
          abgeschlossen_am: string | null
          angelegt_am: string
          angelegt_von: string | null
          anzahl: number
          arten: Database["public"]["Enums"]["forderungsart"][]
          automatisch: boolean
          bezeichnung: string
          datei_pfad: string | null
          eingereicht_am: string | null
          einzugstag: string
          glaeubiger_id: string | null
          id: string
          pain_version: string | null
          stand: Database["public"]["Enums"]["einzugsstand"]
          summe_cent: number
        }
        Insert: {
          abbruch_grund?: string | null
          abgebrochen_am?: string | null
          abgeschlossen_am?: string | null
          angelegt_am?: string
          angelegt_von?: string | null
          anzahl?: number
          arten?: Database["public"]["Enums"]["forderungsart"][]
          automatisch?: boolean
          bezeichnung: string
          datei_pfad?: string | null
          eingereicht_am?: string | null
          einzugstag: string
          glaeubiger_id?: string | null
          id?: string
          pain_version?: string | null
          stand?: Database["public"]["Enums"]["einzugsstand"]
          summe_cent?: number
        }
        Update: {
          abbruch_grund?: string | null
          abgebrochen_am?: string | null
          abgeschlossen_am?: string | null
          angelegt_am?: string
          angelegt_von?: string | null
          anzahl?: number
          arten?: Database["public"]["Enums"]["forderungsart"][]
          automatisch?: boolean
          bezeichnung?: string
          datei_pfad?: string | null
          eingereicht_am?: string | null
          einzugstag?: string
          glaeubiger_id?: string | null
          id?: string
          pain_version?: string | null
          stand?: Database["public"]["Enums"]["einzugsstand"]
          summe_cent?: number
        }
        Relationships: [
          {
            foreignKeyName: "einzuege_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      entnahmen: {
        Row: {
          angelegt_am: string
          eingetragen_von: string | null
          einzelpreis_cent: number
          forderung_id: string | null
          getraenk_id: string
          id: string
          kiosk_geraet_id: string | null
          menge: number
          monat: string
          person_id: string
          quelle: Database["public"]["Enums"]["entnahmequelle"]
          storniert_am: string | null
          storniert_von: string | null
          storno_grund: string | null
          summe_cent: number | null
        }
        Insert: {
          angelegt_am?: string
          eingetragen_von?: string | null
          einzelpreis_cent: number
          forderung_id?: string | null
          getraenk_id: string
          id?: string
          kiosk_geraet_id?: string | null
          menge: number
          monat: string
          person_id: string
          quelle: Database["public"]["Enums"]["entnahmequelle"]
          storniert_am?: string | null
          storniert_von?: string | null
          storno_grund?: string | null
          summe_cent?: number | null
        }
        Update: {
          angelegt_am?: string
          eingetragen_von?: string | null
          einzelpreis_cent?: number
          forderung_id?: string | null
          getraenk_id?: string
          id?: string
          kiosk_geraet_id?: string | null
          menge?: number
          monat?: string
          person_id?: string
          quelle?: Database["public"]["Enums"]["entnahmequelle"]
          storniert_am?: string | null
          storniert_von?: string | null
          storno_grund?: string | null
          summe_cent?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "entnahmen_eingetragen_von_fkey"
            columns: ["eingetragen_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "entnahmen_forderung_id_fkey"
            columns: ["forderung_id"]
            isOneToOne: false
            referencedRelation: "forderungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "entnahmen_getraenk_id_fkey"
            columns: ["getraenk_id"]
            isOneToOne: false
            referencedRelation: "getraenke"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "entnahmen_kiosk_geraet_id_fkey"
            columns: ["kiosk_geraet_id"]
            isOneToOne: false
            referencedRelation: "kiosk_geraete"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "entnahmen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "entnahmen_storniert_von_fkey"
            columns: ["storniert_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      forderungen: {
        Row: {
          angelegt_am: string
          anmeldung_id: string | null
          art: Database["public"]["Enums"]["forderungsart"]
          beitragszuordnung_id: string | null
          belegung_id: string | null
          betrag_cent: number
          bezeichnung: string
          faellig_ab: string
          geaendert_am: string
          id: string
          mitgliedschaft_id: string | null
          person_id: string
          storniert_am: string | null
          storniert_von: string | null
          storno_grund: string | null
          zeitraum: string | null
        }
        Insert: {
          angelegt_am?: string
          anmeldung_id?: string | null
          art: Database["public"]["Enums"]["forderungsart"]
          beitragszuordnung_id?: string | null
          belegung_id?: string | null
          betrag_cent: number
          bezeichnung: string
          faellig_ab: string
          geaendert_am?: string
          id?: string
          mitgliedschaft_id?: string | null
          person_id: string
          storniert_am?: string | null
          storniert_von?: string | null
          storno_grund?: string | null
          zeitraum?: string | null
        }
        Update: {
          angelegt_am?: string
          anmeldung_id?: string | null
          art?: Database["public"]["Enums"]["forderungsart"]
          beitragszuordnung_id?: string | null
          belegung_id?: string | null
          betrag_cent?: number
          bezeichnung?: string
          faellig_ab?: string
          geaendert_am?: string
          id?: string
          mitgliedschaft_id?: string | null
          person_id?: string
          storniert_am?: string | null
          storniert_von?: string | null
          storno_grund?: string | null
          zeitraum?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "forderungen_anmeldung_id_fkey"
            columns: ["anmeldung_id"]
            isOneToOne: false
            referencedRelation: "anmeldungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "forderungen_beitragszuordnung_id_fkey"
            columns: ["beitragszuordnung_id"]
            isOneToOne: false
            referencedRelation: "beitragszuordnungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "forderungen_belegung_id_fkey"
            columns: ["belegung_id"]
            isOneToOne: false
            referencedRelation: "belegungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "forderungen_mitgliedschaft_id_fkey"
            columns: ["mitgliedschaft_id"]
            isOneToOne: false
            referencedRelation: "mitgliedschaften"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "forderungen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "forderungen_storniert_von_fkey"
            columns: ["storniert_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      getraenke: {
        Row: {
          aktiv: boolean
          angelegt_am: string
          beschreibung: string | null
          geaendert_am: string
          id: string
          kategorie: Database["public"]["Enums"]["getraenkekategorie"]
          name: string
          position: number
        }
        Insert: {
          aktiv?: boolean
          angelegt_am?: string
          beschreibung?: string | null
          geaendert_am?: string
          id?: string
          kategorie?: Database["public"]["Enums"]["getraenkekategorie"]
          name: string
          position?: number
        }
        Update: {
          aktiv?: boolean
          angelegt_am?: string
          beschreibung?: string | null
          geaendert_am?: string
          id?: string
          kategorie?: Database["public"]["Enums"]["getraenkekategorie"]
          name?: string
          position?: number
        }
        Relationships: []
      }
      getraenkepreise: {
        Row: {
          angelegt_am: string
          getraenk_id: string
          gueltig_ab: string
          preis_cent: number
        }
        Insert: {
          angelegt_am?: string
          getraenk_id: string
          gueltig_ab: string
          preis_cent: number
        }
        Update: {
          angelegt_am?: string
          getraenk_id?: string
          gueltig_ab?: string
          preis_cent?: number
        }
        Relationships: [
          {
            foreignKeyName: "getraenkepreise_getraenk_id_fkey"
            columns: ["getraenk_id"]
            isOneToOne: false
            referencedRelation: "getraenke"
            referencedColumns: ["id"]
          },
        ]
      }
      kiosk_geraete: {
        Row: {
          aktiv: boolean
          angelegt_am: string
          angelegt_von: string | null
          anmeldung_id: string
          id: string
          name: string
          ort: string | null
          zuletzt_gesehen_am: string | null
        }
        Insert: {
          aktiv?: boolean
          angelegt_am?: string
          angelegt_von?: string | null
          anmeldung_id: string
          id?: string
          name: string
          ort?: string | null
          zuletzt_gesehen_am?: string | null
        }
        Update: {
          aktiv?: boolean
          angelegt_am?: string
          angelegt_von?: string | null
          anmeldung_id?: string
          id?: string
          name?: string
          ort?: string | null
          zuletzt_gesehen_am?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "kiosk_geraete_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      lastschrift_posten: {
        Row: {
          betrag_cent: number
          forderung_id: string
          gilt: boolean
          herausgenommen: boolean
          id: string
          lastschrift_id: string
        }
        Insert: {
          betrag_cent: number
          forderung_id: string
          gilt?: boolean
          herausgenommen?: boolean
          id?: string
          lastschrift_id: string
        }
        Update: {
          betrag_cent?: number
          forderung_id?: string
          gilt?: boolean
          herausgenommen?: boolean
          id?: string
          lastschrift_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "lastschrift_posten_forderung_id_fkey"
            columns: ["forderung_id"]
            isOneToOne: false
            referencedRelation: "forderungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lastschrift_posten_lastschrift_id_fkey"
            columns: ["lastschrift_id"]
            isOneToOne: false
            referencedRelation: "lastschriften"
            referencedColumns: ["id"]
          },
        ]
      }
      lastschriften: {
        Row: {
          angekuendigt_am: string | null
          angekuendigt_cent: number | null
          angelegt_am: string
          bankverbindung_id: string
          betrag_cent: number
          eingezogen_am: string | null
          einzug_id: string
          id: string
          kennung: string
          mandat_erteilt_am: string
          mandat_id: string
          mandatsreferenz: string
          stand: Database["public"]["Enums"]["lastschriftstand"]
          zahler_id: string
        }
        Insert: {
          angekuendigt_am?: string | null
          angekuendigt_cent?: number | null
          angelegt_am?: string
          bankverbindung_id: string
          betrag_cent: number
          eingezogen_am?: string | null
          einzug_id: string
          id?: string
          kennung: string
          mandat_erteilt_am: string
          mandat_id: string
          mandatsreferenz: string
          stand?: Database["public"]["Enums"]["lastschriftstand"]
          zahler_id: string
        }
        Update: {
          angekuendigt_am?: string | null
          angekuendigt_cent?: number | null
          angelegt_am?: string
          bankverbindung_id?: string
          betrag_cent?: number
          eingezogen_am?: string | null
          einzug_id?: string
          id?: string
          kennung?: string
          mandat_erteilt_am?: string
          mandat_id?: string
          mandatsreferenz?: string
          stand?: Database["public"]["Enums"]["lastschriftstand"]
          zahler_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "lastschriften_bankverbindung_id_fkey"
            columns: ["bankverbindung_id"]
            isOneToOne: false
            referencedRelation: "bankverbindungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lastschriften_einzug_id_fkey"
            columns: ["einzug_id"]
            isOneToOne: false
            referencedRelation: "einzuege"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lastschriften_mandat_id_fkey"
            columns: ["mandat_id"]
            isOneToOne: false
            referencedRelation: "mandate"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "lastschriften_zahler_id_fkey"
            columns: ["zahler_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      mandate: {
        Row: {
          angelegt_am: string
          angelegt_von: string | null
          bankverbindung_id: string
          beendet_am: string | null
          erteilt_am: string
          erteilt_online_am: string | null
          gesperrt_am: string | null
          gesperrt_von: string | null
          id: string
          inhaber_bestaetigt: string | null
          mandatstext: string | null
          person_id: string
          referenz: string
          sperrgrund: string | null
          stand: Database["public"]["Enums"]["mandatsstand"]
          zuletzt_genutzt_am: string | null
        }
        Insert: {
          angelegt_am?: string
          angelegt_von?: string | null
          bankverbindung_id: string
          beendet_am?: string | null
          erteilt_am: string
          erteilt_online_am?: string | null
          gesperrt_am?: string | null
          gesperrt_von?: string | null
          id?: string
          inhaber_bestaetigt?: string | null
          mandatstext?: string | null
          person_id: string
          referenz: string
          sperrgrund?: string | null
          stand?: Database["public"]["Enums"]["mandatsstand"]
          zuletzt_genutzt_am?: string | null
        }
        Update: {
          angelegt_am?: string
          angelegt_von?: string | null
          bankverbindung_id?: string
          beendet_am?: string | null
          erteilt_am?: string
          erteilt_online_am?: string | null
          gesperrt_am?: string | null
          gesperrt_von?: string | null
          id?: string
          inhaber_bestaetigt?: string | null
          mandatstext?: string | null
          person_id?: string
          referenz?: string
          sperrgrund?: string | null
          stand?: Database["public"]["Enums"]["mandatsstand"]
          zuletzt_genutzt_am?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "mandate_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mandate_bankverbindung_derselben_person"
            columns: ["bankverbindung_id", "person_id"]
            isOneToOne: false
            referencedRelation: "bankverbindungen"
            referencedColumns: ["id", "person_id"]
          },
          {
            foreignKeyName: "mandate_gesperrt_von_fkey"
            columns: ["gesperrt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mandate_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      merkmale: {
        Row: {
          gesetzt_am: string
          gesetzt_von: string | null
          id: string
          merkmalsart_id: string
          option_id: string | null
          person_id: string
          textwert: string | null
        }
        Insert: {
          gesetzt_am?: string
          gesetzt_von?: string | null
          id?: string
          merkmalsart_id: string
          option_id?: string | null
          person_id: string
          textwert?: string | null
        }
        Update: {
          gesetzt_am?: string
          gesetzt_von?: string | null
          id?: string
          merkmalsart_id?: string
          option_id?: string | null
          person_id?: string
          textwert?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "merkmale_gesetzt_von_fkey"
            columns: ["gesetzt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merkmale_merkmalsart_id_fkey"
            columns: ["merkmalsart_id"]
            isOneToOne: false
            referencedRelation: "merkmalsarten"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merkmale_option_id_fkey"
            columns: ["option_id"]
            isOneToOne: false
            referencedRelation: "merkmalsoptionen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merkmale_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      merkmalsarten: {
        Row: {
          aktiv: boolean
          angelegt_am: string
          beschreibung: string
          code: string
          einwilligung: boolean
          geaendert_am: string
          id: string
          mehrfach: boolean
          name: string
          reihenfolge: number
          selbst_aenderbar: boolean
          wertart: Database["public"]["Enums"]["wertart"]
        }
        Insert: {
          aktiv?: boolean
          angelegt_am?: string
          beschreibung: string
          code: string
          einwilligung?: boolean
          geaendert_am?: string
          id?: string
          mehrfach?: boolean
          name: string
          reihenfolge?: number
          selbst_aenderbar?: boolean
          wertart?: Database["public"]["Enums"]["wertart"]
        }
        Update: {
          aktiv?: boolean
          angelegt_am?: string
          beschreibung?: string
          code?: string
          einwilligung?: boolean
          geaendert_am?: string
          id?: string
          mehrfach?: boolean
          name?: string
          reihenfolge?: number
          selbst_aenderbar?: boolean
          wertart?: Database["public"]["Enums"]["wertart"]
        }
        Relationships: []
      }
      merkmalsoptionen: {
        Row: {
          aktiv: boolean
          bezeichnung: string
          id: string
          merkmalsart_id: string
          reihenfolge: number
          wert: string
        }
        Insert: {
          aktiv?: boolean
          bezeichnung: string
          id?: string
          merkmalsart_id: string
          reihenfolge?: number
          wert: string
        }
        Update: {
          aktiv?: boolean
          bezeichnung?: string
          id?: string
          merkmalsart_id?: string
          reihenfolge?: number
          wert?: string
        }
        Relationships: [
          {
            foreignKeyName: "merkmalsoptionen_merkmalsart_id_fkey"
            columns: ["merkmalsart_id"]
            isOneToOne: false
            referencedRelation: "merkmalsarten"
            referencedColumns: ["id"]
          },
        ]
      }
      mitgliedsantraege: {
        Row: {
          antragsteller_id: string | null
          bestaetigt_am: string | null
          eingegangen_am: string
          email: string
          id: string
          ip_hash: string | null
          mail_gesendet_am: string | null
          mails: number
          nachricht: string | null
          offen: boolean
          spam_am: string | null
          spam_von: string | null
          token_hash: string | null
          user_agent: string | null
        }
        Insert: {
          antragsteller_id?: string | null
          bestaetigt_am?: string | null
          eingegangen_am?: string
          email: string
          id?: string
          ip_hash?: string | null
          mail_gesendet_am?: string | null
          mails?: number
          nachricht?: string | null
          offen?: boolean
          spam_am?: string | null
          spam_von?: string | null
          token_hash?: string | null
          user_agent?: string | null
        }
        Update: {
          antragsteller_id?: string | null
          bestaetigt_am?: string | null
          eingegangen_am?: string
          email?: string
          id?: string
          ip_hash?: string | null
          mail_gesendet_am?: string | null
          mails?: number
          nachricht?: string | null
          offen?: boolean
          spam_am?: string | null
          spam_von?: string | null
          token_hash?: string | null
          user_agent?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "mitgliedsantraege_antragsteller_id_fkey"
            columns: ["antragsteller_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mitgliedsantraege_spam_von_fkey"
            columns: ["spam_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      mitgliedschaften: {
        Row: {
          altdaten: Json | null
          angelegt_am: string
          austritt_vollzogen_am: string | null
          beginn: string
          beitragsgemeinschaft_id: string | null
          ebusy_id: number | null
          ende: string | null
          geaendert_am: string
          gekuendigt_am: string | null
          herkunft: Database["public"]["Enums"]["herkunft"]
          id: string
          import_hinweise: string | null
          importiert_am: string | null
          kuendigung_bestaetigt_am: string | null
          kuendigung_bestaetigt_von: string | null
          kuendigung_grund: string | null
          notizen: string | null
          nummer: string
          person_id: string
          pfand_erledigt_am: string | null
          pfand_rueckgabe_am: string | null
          pfand_vor_app: boolean
          schluessel: boolean
          spielrecht: Database["public"]["Enums"]["spielrecht"]
          spielrecht_seit: string | null
          zahler_id: string | null
        }
        Insert: {
          altdaten?: Json | null
          angelegt_am?: string
          austritt_vollzogen_am?: string | null
          beginn: string
          beitragsgemeinschaft_id?: string | null
          ebusy_id?: number | null
          ende?: string | null
          geaendert_am?: string
          gekuendigt_am?: string | null
          herkunft?: Database["public"]["Enums"]["herkunft"]
          id?: string
          import_hinweise?: string | null
          importiert_am?: string | null
          kuendigung_bestaetigt_am?: string | null
          kuendigung_bestaetigt_von?: string | null
          kuendigung_grund?: string | null
          notizen?: string | null
          nummer: string
          person_id: string
          pfand_erledigt_am?: string | null
          pfand_rueckgabe_am?: string | null
          pfand_vor_app?: boolean
          schluessel?: boolean
          spielrecht?: Database["public"]["Enums"]["spielrecht"]
          spielrecht_seit?: string | null
          zahler_id?: string | null
        }
        Update: {
          altdaten?: Json | null
          angelegt_am?: string
          austritt_vollzogen_am?: string | null
          beginn?: string
          beitragsgemeinschaft_id?: string | null
          ebusy_id?: number | null
          ende?: string | null
          geaendert_am?: string
          gekuendigt_am?: string | null
          herkunft?: Database["public"]["Enums"]["herkunft"]
          id?: string
          import_hinweise?: string | null
          importiert_am?: string | null
          kuendigung_bestaetigt_am?: string | null
          kuendigung_bestaetigt_von?: string | null
          kuendigung_grund?: string | null
          notizen?: string | null
          nummer?: string
          person_id?: string
          pfand_erledigt_am?: string | null
          pfand_rueckgabe_am?: string | null
          pfand_vor_app?: boolean
          schluessel?: boolean
          spielrecht?: Database["public"]["Enums"]["spielrecht"]
          spielrecht_seit?: string | null
          zahler_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "mitgliedschaften_beitragsgemeinschaft_id_fkey"
            columns: ["beitragsgemeinschaft_id"]
            isOneToOne: false
            referencedRelation: "beitragsgemeinschaften"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mitgliedschaften_kuendigung_bestaetigt_von_fkey"
            columns: ["kuendigung_bestaetigt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mitgliedschaften_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mitgliedschaften_zahler_id_fkey"
            columns: ["zahler_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      mitspieler: {
        Row: {
          angelegt_am: string
          belegung_id: string
          gast_name: string | null
          id: string
          person_id: string | null
        }
        Insert: {
          angelegt_am?: string
          belegung_id: string
          gast_name?: string | null
          id?: string
          person_id?: string | null
        }
        Update: {
          angelegt_am?: string
          belegung_id?: string
          gast_name?: string | null
          id?: string
          person_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "mitspieler_belegung_id_fkey"
            columns: ["belegung_id"]
            isOneToOne: false
            referencedRelation: "belegungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "mitspieler_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      notizen: {
        Row: {
          angelegt_am: string
          id: string
          person_id: string
          text: string
          verfasser_name: string | null
          verfasst_von: string | null
        }
        Insert: {
          angelegt_am?: string
          id?: string
          person_id: string
          text: string
          verfasser_name?: string | null
          verfasst_von?: string | null
        }
        Update: {
          angelegt_am?: string
          id?: string
          person_id?: string
          text?: string
          verfasser_name?: string | null
          verfasst_von?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "notizen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notizen_verfasst_von_fkey"
            columns: ["verfasst_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      personen: {
        Row: {
          altdaten: Json | null
          angelegt_am: string
          anrede: Database["public"]["Enums"]["anrede"] | null
          auth_user_id: string | null
          ebusy_person_id: number | null
          eingeladen_am: string | null
          email: string | null
          geaendert_am: string
          geburtsdatum: string | null
          geloescht_am: string | null
          geschlecht: Database["public"]["Enums"]["geschlecht"] | null
          gesperrt_am: string | null
          gesperrt_von: string | null
          herkunft: Database["public"]["Enums"]["herkunft"]
          id: string
          import_hinweise: string | null
          importiert_am: string | null
          land: string | null
          lk: string | null
          loesch_erinnerung_am: string | null
          mobil: string | null
          nachname: string
          notfall_beziehung: string | null
          notfall_name: string | null
          notfall_telefon: string | null
          nuliga_id: string | null
          onboarding_abgeschlossen_am: string | null
          onboarding_stammdaten_am: string | null
          ort: string | null
          plz: string | null
          staatsangehoerigkeit: string | null
          strasse: string | null
          telefon: string | null
          titel: string | null
          volljaehrig_gemeldet_am: string | null
          vorname: string
          zugang_pausiert_am: string | null
        }
        Insert: {
          altdaten?: Json | null
          angelegt_am?: string
          anrede?: Database["public"]["Enums"]["anrede"] | null
          auth_user_id?: string | null
          ebusy_person_id?: number | null
          eingeladen_am?: string | null
          email?: string | null
          geaendert_am?: string
          geburtsdatum?: string | null
          geloescht_am?: string | null
          geschlecht?: Database["public"]["Enums"]["geschlecht"] | null
          gesperrt_am?: string | null
          gesperrt_von?: string | null
          herkunft?: Database["public"]["Enums"]["herkunft"]
          id?: string
          import_hinweise?: string | null
          importiert_am?: string | null
          land?: string | null
          lk?: string | null
          loesch_erinnerung_am?: string | null
          mobil?: string | null
          nachname: string
          notfall_beziehung?: string | null
          notfall_name?: string | null
          notfall_telefon?: string | null
          nuliga_id?: string | null
          onboarding_abgeschlossen_am?: string | null
          onboarding_stammdaten_am?: string | null
          ort?: string | null
          plz?: string | null
          staatsangehoerigkeit?: string | null
          strasse?: string | null
          telefon?: string | null
          titel?: string | null
          volljaehrig_gemeldet_am?: string | null
          vorname: string
          zugang_pausiert_am?: string | null
        }
        Update: {
          altdaten?: Json | null
          angelegt_am?: string
          anrede?: Database["public"]["Enums"]["anrede"] | null
          auth_user_id?: string | null
          ebusy_person_id?: number | null
          eingeladen_am?: string | null
          email?: string | null
          geaendert_am?: string
          geburtsdatum?: string | null
          geloescht_am?: string | null
          geschlecht?: Database["public"]["Enums"]["geschlecht"] | null
          gesperrt_am?: string | null
          gesperrt_von?: string | null
          herkunft?: Database["public"]["Enums"]["herkunft"]
          id?: string
          import_hinweise?: string | null
          importiert_am?: string | null
          land?: string | null
          lk?: string | null
          loesch_erinnerung_am?: string | null
          mobil?: string | null
          nachname?: string
          notfall_beziehung?: string | null
          notfall_name?: string | null
          notfall_telefon?: string | null
          nuliga_id?: string | null
          onboarding_abgeschlossen_am?: string | null
          onboarding_stammdaten_am?: string | null
          ort?: string | null
          plz?: string | null
          staatsangehoerigkeit?: string | null
          strasse?: string | null
          telefon?: string | null
          titel?: string | null
          volljaehrig_gemeldet_am?: string | null
          vorname?: string
          zugang_pausiert_am?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "personen_gesperrt_von_fkey"
            columns: ["gesperrt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      plaetze: {
        Row: {
          aktiv: boolean
          angelegt_am: string
          ebusy_id: number | null
          geaendert_am: string
          id: string
          kurzname: string
          name: string
          position: number
          zusatz: string | null
        }
        Insert: {
          aktiv?: boolean
          angelegt_am?: string
          ebusy_id?: number | null
          geaendert_am?: string
          id?: string
          kurzname: string
          name: string
          position?: number
          zusatz?: string | null
        }
        Update: {
          aktiv?: boolean
          angelegt_am?: string
          ebusy_id?: number | null
          geaendert_am?: string
          id?: string
          kurzname?: string
          name?: string
          position?: number
          zusatz?: string | null
        }
        Relationships: []
      }
      protokoll: {
        Row: {
          aenderung: Json
          aktion: string
          betrifft_id: string | null
          ereignis: string | null
          geaendert_am: string
          gehandelt_als: string | null
          gehandelt_von: string | null
          id: number
          kennung: Json | null
          tabelle: string
          zeile_id: string | null
        }
        Insert: {
          aenderung?: Json
          aktion: string
          betrifft_id?: string | null
          ereignis?: string | null
          geaendert_am?: string
          gehandelt_als?: string | null
          gehandelt_von?: string | null
          id?: never
          kennung?: Json | null
          tabelle: string
          zeile_id?: string | null
        }
        Update: {
          aenderung?: Json
          aktion?: string
          betrifft_id?: string | null
          ereignis?: string | null
          geaendert_am?: string
          gehandelt_als?: string | null
          gehandelt_von?: string | null
          id?: never
          kennung?: Json | null
          tabelle?: string
          zeile_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "protokoll_gehandelt_von_fkey"
            columns: ["gehandelt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      push_geraete: {
        Row: {
          anbieter: string
          angelegt_am: string
          geraetename: string | null
          id: string
          person_id: string
          plattform: string
          stillgelegt_am: string | null
          token: string
          zuletzt_gesehen_am: string
        }
        Insert: {
          anbieter: string
          angelegt_am?: string
          geraetename?: string | null
          id?: string
          person_id: string
          plattform: string
          stillgelegt_am?: string | null
          token: string
          zuletzt_gesehen_am?: string
        }
        Update: {
          anbieter?: string
          angelegt_am?: string
          geraetename?: string | null
          id?: string
          person_id?: string
          plattform?: string
          stillgelegt_am?: string | null
          token?: string
          zuletzt_gesehen_am?: string
        }
        Relationships: [
          {
            foreignKeyName: "push_geraete_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      rechtstexte: {
        Row: {
          aktiv: boolean
          angelegt_am: string
          code: string
          fassung: number
          gilt_fuer: Database["public"]["Enums"]["rechtstext_kreis"]
          gueltig_ab: string
          id: string
          text_md: string
          titel: string
        }
        Insert: {
          aktiv?: boolean
          angelegt_am?: string
          code: string
          fassung: number
          gilt_fuer?: Database["public"]["Enums"]["rechtstext_kreis"]
          gueltig_ab?: string
          id?: string
          text_md: string
          titel: string
        }
        Update: {
          aktiv?: boolean
          angelegt_am?: string
          code?: string
          fassung?: number
          gilt_fuer?: Database["public"]["Enums"]["rechtstext_kreis"]
          gueltig_ab?: string
          id?: string
          text_md?: string
          titel?: string
        }
        Relationships: []
      }
      rollen: {
        Row: {
          erteilt_am: string
          erteilt_von: string | null
          person_id: string
          rolle: Database["public"]["Enums"]["rolle"]
        }
        Insert: {
          erteilt_am?: string
          erteilt_von?: string | null
          person_id: string
          rolle: Database["public"]["Enums"]["rolle"]
        }
        Update: {
          erteilt_am?: string
          erteilt_von?: string | null
          person_id?: string
          rolle?: Database["public"]["Enums"]["rolle"]
        }
        Relationships: [
          {
            foreignKeyName: "rollen_erteilt_von_fkey"
            columns: ["erteilt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rollen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      rueckgaben: {
        Row: {
          angelegt_am: string
          aufgeloest_am: string | null
          aufgeloest_von: string | null
          aufloesung: Database["public"]["Enums"]["rueckgabefolge"] | null
          bankgebuehr_cent: number
          datum: string
          erfasst_von: string | null
          folge: Database["public"]["Enums"]["rueckgabefolge"]
          gebuehr_forderung_id: string | null
          grund: string | null
          id: string
          lastschrift_id: string
          mandat_gesperrt: boolean
        }
        Insert: {
          angelegt_am?: string
          aufgeloest_am?: string | null
          aufgeloest_von?: string | null
          aufloesung?: Database["public"]["Enums"]["rueckgabefolge"] | null
          bankgebuehr_cent?: number
          datum: string
          erfasst_von?: string | null
          folge: Database["public"]["Enums"]["rueckgabefolge"]
          gebuehr_forderung_id?: string | null
          grund?: string | null
          id?: string
          lastschrift_id: string
          mandat_gesperrt?: boolean
        }
        Update: {
          angelegt_am?: string
          aufgeloest_am?: string | null
          aufgeloest_von?: string | null
          aufloesung?: Database["public"]["Enums"]["rueckgabefolge"] | null
          bankgebuehr_cent?: number
          datum?: string
          erfasst_von?: string | null
          folge?: Database["public"]["Enums"]["rueckgabefolge"]
          gebuehr_forderung_id?: string | null
          grund?: string | null
          id?: string
          lastschrift_id?: string
          mandat_gesperrt?: boolean
        }
        Relationships: [
          {
            foreignKeyName: "rueckgaben_aufgeloest_von_fkey"
            columns: ["aufgeloest_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rueckgaben_erfasst_von_fkey"
            columns: ["erfasst_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rueckgaben_gebuehr_forderung_id_fkey"
            columns: ["gebuehr_forderung_id"]
            isOneToOne: false
            referencedRelation: "forderungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rueckgaben_lastschrift_id_fkey"
            columns: ["lastschrift_id"]
            isOneToOne: true
            referencedRelation: "lastschriften"
            referencedColumns: ["id"]
          },
        ]
      }
      rueckmeldung_stimmen: {
        Row: {
          angelegt_am: string
          person_id: string
          rueckmeldung_id: string
        }
        Insert: {
          angelegt_am?: string
          person_id: string
          rueckmeldung_id: string
        }
        Update: {
          angelegt_am?: string
          person_id?: string
          rueckmeldung_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "rueckmeldung_stimmen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rueckmeldung_stimmen_rueckmeldung_id_fkey"
            columns: ["rueckmeldung_id"]
            isOneToOne: false
            referencedRelation: "rueckmeldungen"
            referencedColumns: ["id"]
          },
        ]
      }
      rueckmeldungen: {
        Row: {
          angelegt_am: string
          app_version: string | null
          art: Database["public"]["Enums"]["rueckmeldungsart"]
          beschreibung: string | null
          entfernt_am: string | null
          entfernt_von: string | null
          id: string
          person_id: string | null
          plattform: string | null
          titel: string
        }
        Insert: {
          angelegt_am?: string
          app_version?: string | null
          art: Database["public"]["Enums"]["rueckmeldungsart"]
          beschreibung?: string | null
          entfernt_am?: string | null
          entfernt_von?: string | null
          id?: string
          person_id?: string | null
          plattform?: string | null
          titel: string
        }
        Update: {
          angelegt_am?: string
          app_version?: string | null
          art?: Database["public"]["Enums"]["rueckmeldungsart"]
          beschreibung?: string | null
          entfernt_am?: string | null
          entfernt_von?: string | null
          id?: string
          person_id?: string | null
          plattform?: string | null
          titel?: string
        }
        Relationships: [
          {
            foreignKeyName: "rueckmeldungen_entfernt_von_fkey"
            columns: ["entfernt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rueckmeldungen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      serien: {
        Row: {
          angelegt_am: string
          angelegt_von: string | null
          beginn: string
          belegungsart_id: string
          ende: string
          gueltig_ab: string
          gueltig_bis: string
          id: string
          platz_id: string
          titel: string
          wochentag: number
        }
        Insert: {
          angelegt_am?: string
          angelegt_von?: string | null
          beginn: string
          belegungsart_id: string
          ende: string
          gueltig_ab: string
          gueltig_bis: string
          id?: string
          platz_id: string
          titel: string
          wochentag: number
        }
        Update: {
          angelegt_am?: string
          angelegt_von?: string | null
          beginn?: string
          belegungsart_id?: string
          ende?: string
          gueltig_ab?: string
          gueltig_bis?: string
          id?: string
          platz_id?: string
          titel?: string
          wochentag?: number
        }
        Relationships: [
          {
            foreignKeyName: "serien_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "serien_belegungsart_id_fkey"
            columns: ["belegungsart_id"]
            isOneToOne: false
            referencedRelation: "belegungsarten"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "serien_platz_id_fkey"
            columns: ["platz_id"]
            isOneToOne: false
            referencedRelation: "plaetze"
            referencedColumns: ["id"]
          },
        ]
      }
      veranstaltungen: {
        Row: {
          abgesagt_am: string | null
          angekuendigt_am: string | null
          angelegt_am: string
          angelegt_von: string | null
          anmeldeschluss: string | null
          art: Database["public"]["Enums"]["veranstaltungsart"]
          beginn: string
          begleitpersonen_erlaubt: boolean
          beschreibung: string | null
          ende: string | null
          erinnert_am: string | null
          geaendert_am: string
          gebuehr_cent: number | null
          gebuehren_am: string | null
          id: string
          mit_anmeldung: boolean
          ort: string | null
          plaetze: number | null
          stand: Database["public"]["Enums"]["veranstaltungsstand"]
          stunden: number | null
          titel: string
          veroeffentlicht_am: string | null
        }
        Insert: {
          abgesagt_am?: string | null
          angekuendigt_am?: string | null
          angelegt_am?: string
          angelegt_von?: string | null
          anmeldeschluss?: string | null
          art: Database["public"]["Enums"]["veranstaltungsart"]
          beginn: string
          begleitpersonen_erlaubt?: boolean
          beschreibung?: string | null
          ende?: string | null
          erinnert_am?: string | null
          geaendert_am?: string
          gebuehr_cent?: number | null
          gebuehren_am?: string | null
          id?: string
          mit_anmeldung?: boolean
          ort?: string | null
          plaetze?: number | null
          stand?: Database["public"]["Enums"]["veranstaltungsstand"]
          stunden?: number | null
          titel: string
          veroeffentlicht_am?: string | null
        }
        Update: {
          abgesagt_am?: string | null
          angekuendigt_am?: string | null
          angelegt_am?: string
          angelegt_von?: string | null
          anmeldeschluss?: string | null
          art?: Database["public"]["Enums"]["veranstaltungsart"]
          beginn?: string
          begleitpersonen_erlaubt?: boolean
          beschreibung?: string | null
          ende?: string | null
          erinnert_am?: string | null
          geaendert_am?: string
          gebuehr_cent?: number | null
          gebuehren_am?: string | null
          id?: string
          mit_anmeldung?: boolean
          ort?: string | null
          plaetze?: number | null
          stand?: Database["public"]["Enums"]["veranstaltungsstand"]
          stunden?: number | null
          titel?: string
          veroeffentlicht_am?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "veranstaltungen_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      vertretungen: {
        Row: {
          angelegt_am: string
          angelegt_von: string | null
          art: Database["public"]["Enums"]["vertretungsart"]
          beendet_am: string | null
          beendet_von: string | null
          gueltig_bis: string
          id: string
          vertretene_id: string
          vertreter_id: string
        }
        Insert: {
          angelegt_am?: string
          angelegt_von?: string | null
          art?: Database["public"]["Enums"]["vertretungsart"]
          beendet_am?: string | null
          beendet_von?: string | null
          gueltig_bis: string
          id?: string
          vertretene_id: string
          vertreter_id: string
        }
        Update: {
          angelegt_am?: string
          angelegt_von?: string | null
          art?: Database["public"]["Enums"]["vertretungsart"]
          beendet_am?: string | null
          beendet_von?: string | null
          gueltig_bis?: string
          id?: string
          vertretene_id?: string
          vertreter_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "vertretungen_angelegt_von_fkey"
            columns: ["angelegt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "vertretungen_beendet_von_fkey"
            columns: ["beendet_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "vertretungen_vertretene_id_fkey"
            columns: ["vertretene_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "vertretungen_vertreter_id_fkey"
            columns: ["vertreter_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
        ]
      }
      zahlungen: {
        Row: {
          angelegt_am: string
          betrag_cent: number
          datum: string
          forderung_id: string
          gebucht_von: string | null
          id: string
          lastschrift_id: string | null
          notiz: string | null
          quelle: Database["public"]["Enums"]["zahlungsquelle"]
          rueckgabe_id: string | null
          weg: Database["public"]["Enums"]["zahlungsweg"]
        }
        Insert: {
          angelegt_am?: string
          betrag_cent: number
          datum: string
          forderung_id: string
          gebucht_von?: string | null
          id?: string
          lastschrift_id?: string | null
          notiz?: string | null
          quelle: Database["public"]["Enums"]["zahlungsquelle"]
          rueckgabe_id?: string | null
          weg: Database["public"]["Enums"]["zahlungsweg"]
        }
        Update: {
          angelegt_am?: string
          betrag_cent?: number
          datum?: string
          forderung_id?: string
          gebucht_von?: string | null
          id?: string
          lastschrift_id?: string | null
          notiz?: string | null
          quelle?: Database["public"]["Enums"]["zahlungsquelle"]
          rueckgabe_id?: string | null
          weg?: Database["public"]["Enums"]["zahlungsweg"]
        }
        Relationships: [
          {
            foreignKeyName: "zahlungen_forderung_id_fkey"
            columns: ["forderung_id"]
            isOneToOne: false
            referencedRelation: "forderungen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "zahlungen_gebucht_von_fkey"
            columns: ["gebucht_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "zahlungen_lastschrift_fk"
            columns: ["lastschrift_id"]
            isOneToOne: false
            referencedRelation: "lastschriften"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "zahlungen_rueckgabe_fk"
            columns: ["rueckgabe_id"]
            isOneToOne: false
            referencedRelation: "rueckgaben"
            referencedColumns: ["id"]
          },
        ]
      }
      zustimmungen: {
        Row: {
          code: string
          erteilt_am: string
          erteilt_von: string | null
          fassung: number
          id: string
          person_id: string
        }
        Insert: {
          code: string
          erteilt_am?: string
          erteilt_von?: string | null
          fassung: number
          id?: string
          person_id: string
        }
        Update: {
          code?: string
          erteilt_am?: string
          erteilt_von?: string | null
          fassung?: number
          id?: string
          person_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "zustimmungen_erteilt_von_fkey"
            columns: ["erteilt_von"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "zustimmungen_person_id_fkey"
            columns: ["person_id"]
            isOneToOne: false
            referencedRelation: "personen"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "zustimmungen_rechtstext_fkey"
            columns: ["code", "fassung"]
            isOneToOne: false
            referencedRelation: "rechtstexte"
            referencedColumns: ["code", "fassung"]
          },
        ]
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      anmeldung_abmelden: { Args: { p_anmeldung: string }; Returns: undefined }
      anmeldung_aendern: {
        Args: {
          p_begleitpersonen: number
          p_bemerkung?: string
          p_veranstaltung: string
        }
        Returns: Database["public"]["Enums"]["anmeldestand"]
      }
      anmeldung_anlegen: {
        Args: {
          p_begleitpersonen?: number
          p_bemerkung?: string
          p_person: string
          p_veranstaltung: string
        }
        Returns: string
      }
      anmeldung_setzen: {
        Args: {
          p_anmeldung: string
          p_begleitpersonen: number
          p_bemerkung?: string
        }
        Returns: undefined
      }
      anmeldung_stand: {
        Args: { p_person_id: string }
        Returns: {
          eingeladen_am: string
          email: string
          gesperrt_am: string
          grund: string
          hat_zugang: boolean
          letzte_anmeldung: string
          volle_rechte: boolean
        }[]
      }
      anmeldung_verknuepfen: {
        Args: { p_auth_user_id: string; p_person_id: string }
        Returns: undefined
      }
      antraege_uebersicht: {
        Args: { p_filter?: string }
        Returns: {
          antrag_id: string
          antragsteller: string
          antragsteller_id: string
          bestaetigt_am: string
          eingegangen_am: string
          email: string
          offene: number
          personen: number
          spam: boolean
        }[]
      }
      antrag_akte: { Args: { p_antrag_id: string }; Returns: Json }
      antrag_als_spam: { Args: { p_antrag_id: string }; Returns: undefined }
      antrag_aus_konto: { Args: { p_daten: Json }; Returns: string }
      antrag_beginnen: {
        Args: { p_daten: Json; p_ip?: string; p_user_agent?: string }
        Returns: {
          antrag_id: string
          email: string
          token: string
          vorname: string
        }[]
      }
      antrag_bestaetigen: { Args: { p_token: string }; Returns: string }
      antrag_bestaetigung_stand: { Args: { p_token: string }; Returns: string }
      antrag_mail_freigeben: {
        Args: { p_antrag_id: string }
        Returns: undefined
      }
      antrag_optionen: {
        Args: never
        Returns: {
          alter_hoechstens: number
          beschreibung: string
          gemeinschaft: Database["public"]["Enums"]["gemeinschaftsart"]
          id: string
          name: string
          preis_cent: number
          staffel: Json
        }[]
      }
      antrag_zurueckziehen: {
        Args: { p_antrag_id: string }
        Returns: undefined
      }
      antragsperson_ablehnen: {
        Args: { p_hinweis?: string; p_id: string }
        Returns: undefined
      }
      antragsperson_annehmen: {
        Args: { p_angaben?: Json; p_id: string }
        Returns: {
          einladen: string[]
          mitgliedschaft_id: string
          nummer: string
          person_id: string
        }[]
      }
      arbeitsdienst_abrechnen: {
        Args: { p_jahr: number }
        Returns: {
          abgerechnet: number
          forderungen: number
          summe_cent: number
        }[]
      }
      arbeitsdienst_regel_entfernen: {
        Args: { p_beitragsart: string; p_gueltig_ab_jahr: number }
        Returns: undefined
      }
      arbeitsdienst_regel_speichern: {
        Args: {
          p_beitragsart: string
          p_gueltig_ab_jahr: number
          p_pflichtstunden: number
          p_pflichtstunden_erstes_jahr: number
        }
        Returns: undefined
      }
      arbeitsdienst_uebersicht: {
        Args: { p_jahr?: number }
        Returns: {
          abgerechnet: boolean
          ausgetreten: boolean
          beitragsarten: string
          betrag_cent: number
          eintraege: number
          fehlend: number
          ist: number
          name: string
          person_id: string
          soll: number
          stundensatz_cent: number
        }[]
      }
      arbeitseinsaetze: {
        Args: { p_jahr?: number }
        Returns: {
          abgesagt: boolean
          angemeldet: number
          beginn: string
          bestaetigt: number
          id: string
          stunden: number
          titel: string
        }[]
      }
      arbeitseinsatz_bestaetigen: {
        Args: { p_anmeldung: string; p_stunden?: number }
        Returns: undefined
      }
      arbeitseinsatz_bestaetigung_zuruecknehmen: {
        Args: { p_anmeldung: string }
        Returns: undefined
      }
      arbeitseinsatz_nachtragen: {
        Args: { p_person: string; p_stunden?: number; p_veranstaltung: string }
        Returns: string
      }
      arbeitsstunden_eintragen: {
        Args: {
          p_beschreibung?: string
          p_person: string
          p_stunden: number
          p_tag: string
        }
        Returns: string
      }
      arbeitsstunden_loeschen: { Args: { p_id: string }; Returns: undefined }
      arbeitsstunden_verwaltung: {
        Args: { p_jahr?: number; p_person: string }
        Returns: {
          angelegt_am: string
          beschreibung: string
          eingetragen_von: string
          id: string
          stunden: number
          tag: string
          veranstaltung_id: string
        }[]
      }
      beitraege_nachziehen_jetzt: {
        Args: never
        Returns: {
          erzeugt: number
          summe_cent: number
          uebersprungen: number
        }[]
      }
      beitraege_vorschau: { Args: { p_jahr: number }; Returns: Json }
      beitragsart_aktiv_setzen: {
        Args: { p_aktiv: boolean; p_id: string }
        Returns: number
      }
      beitragsart_speichern: {
        Args: { p_daten: Json; p_id: string }
        Returns: string
      }
      beitragsart_zuordnen: {
        Args: {
          p_angaben?: Json
          p_beitragsart_id: string
          p_mitgliedschaft_id: string
        }
        Returns: string
      }
      beitragsarten_uebersicht: {
        Args: { p_jahr: number }
        Returns: {
          aktiv: boolean
          alter_hoechstens: number
          arbeitsdienst_gueltig_ab_jahr: number
          arbeitsdienst_naechste: Json
          beschreibung: string
          code: string
          gemeinschaft: Database["public"]["Enums"]["gemeinschaftsart"]
          id: string
          im_antrag: boolean
          laufzeit_jahre: number
          nachfolge_id: string
          nachfolge_name: string
          naechster_preis_ab_jahr: number
          naechster_preis_cent: number
          name: string
          pflichtstunden: number
          pflichtstunden_erstes_jahr: number
          preis_ab_jahr: number
          preis_cent: number
          reihenfolge: number
          staffel: Json
          zuordnungen: number
        }[]
      }
      beitragsgemeinschaft_aufloesen: {
        Args: { p_id: string }
        Returns: undefined
      }
      beitragsgemeinschaft_bilden: {
        Args: {
          p_angaben?: Json
          p_beitragsart_id: string
          p_mitgliedschaft_a: string
          p_mitgliedschaft_b: string
        }
        Returns: string
      }
      beitragspreis_setzen: {
        Args: {
          p_beitragsart_id: string
          p_betrag_cent: number
          p_gueltig_ab_jahr: number
        }
        Returns: undefined
      }
      beitragsstaffel_setzen: {
        Args: { p_beitragsart_id: string; p_staffel: Json }
        Returns: undefined
      }
      beitragszuordnung_aendern: {
        Args: { p_hinweis: string; p_id: string }
        Returns: undefined
      }
      beitragszuordnung_entfernen: {
        Args: { p_id: string }
        Returns: undefined
      }
      beitragszuordnungen: {
        Args: { p_mitgliedschaft_id: string }
        Returns: {
          anteil_prozent: number
          beitragsart_id: string
          beitragsart_name: string
          berechnet_bis: string
          betrag_cent: number
          gemeinschaft: Database["public"]["Enums"]["gemeinschaftsart"]
          gueltig_ab: string
          gueltig_bis: string
          hinweis: string
          id: string
          jahr: number
          preis_cent: number
        }[]
      }
      belegungsart_speichern: {
        Args: {
          p_aktiv?: boolean
          p_dauer_minuten?: number
          p_max_spieler?: number
          p_min_spieler?: number
          p_mitspieler_pflicht?: boolean
          p_name: string
          p_position?: number
          p_schluessel: string
          p_sorte: Database["public"]["Enums"]["belegungssorte"]
          p_zaehlt_kontingent?: boolean
        }
        Returns: string
      }
      belegungsarten_aktiv: {
        Args: { p_sorte: Database["public"]["Enums"]["belegungssorte"] }
        Returns: {
          dauer_minuten: number
          max_spieler: number
          min_spieler: number
          mitspieler_pflicht: boolean
          name: string
          position: number
          schluessel: string
        }[]
      }
      belegungsarten_uebersicht: {
        Args: never
        Returns: {
          aktiv: boolean
          dauer_minuten: number
          id: string
          max_spieler: number
          min_spieler: number
          mitspieler_pflicht: boolean
          name: string
          position: number
          schluessel: string
          sorte: Database["public"]["Enums"]["belegungssorte"]
          zaehlt_kontingent: boolean
        }[]
      }
      benachrichtigungen_gelesen: {
        Args: { p_ids?: string[] }
        Returns: number
      }
      benachrichtigungsart_setzen: {
        Args: { p_art: string; p_mail: boolean; p_push: boolean }
        Returns: undefined
      }
      buchung_anlegen: {
        Args: {
          p_art: string
          p_beginn: string
          p_fuer?: string
          p_gaeste?: string[]
          p_lk_bis?: number
          p_lk_von?: number
          p_mitspieler?: string[]
          p_platz: string
          p_sucht?: boolean
        }
        Returns: string
      }
      buchung_austragen: { Args: { p_id: string }; Returns: undefined }
      buchung_mitspielen: { Args: { p_id: string }; Returns: undefined }
      buchung_mitspieler_setzen: {
        Args: { p_gaeste?: string[]; p_id: string; p_mitspieler?: string[] }
        Returns: undefined
      }
      buchung_stornieren: {
        Args: { p_grund?: string; p_id: string }
        Returns: undefined
      }
      buchung_suche_setzen: {
        Args: {
          p_fuer?: string
          p_id: string
          p_lk_bis?: number
          p_lk_von?: number
          p_sucht: boolean
        }
        Returns: undefined
      }
      buchung_umsetzen: {
        Args: {
          p_beginn: string
          p_grund?: string
          p_id: string
          p_platz: string
        }
        Returns: undefined
      }
      buchungsregeln: {
        Args: never
        Returns: {
          anzeige_minuten: number
          gastgebuehr_cent: number
          max_offen: number
          oeffnung: string
          raster_minuten: number
          schluss: string
          vorlauf_tage: number
        }[]
      }
      einstellungen_setzen: { Args: { p_werte: Json }; Returns: number }
      einzuege_uebersicht: { Args: { p_grenze?: number }; Returns: Json }
      einzug: { Args: { p_id: string }; Returns: Json }
      einzug_abbrechen: {
        Args: { p_einzug: string; p_grund: string }
        Returns: undefined
      }
      einzug_abgelehnt: {
        Args: { p_einzug: string; p_grund: string }
        Returns: undefined
      }
      einzug_datei_daten: { Args: { p_einzug: string }; Returns: Json }
      einzug_datei_vermerken: {
        Args: {
          p_anzahl: number
          p_einzug: string
          p_pfad: string
          p_summe_cent: number
        }
        Returns: undefined
      }
      einzug_datei_verwerfen: { Args: { p_einzug: string }; Returns: undefined }
      einzug_eingereicht: {
        Args: { p_am?: string; p_einzug: string }
        Returns: undefined
      }
      einzug_vorbereiten: {
        Args: {
          p_arten?: Database["public"]["Enums"]["forderungsart"][]
          p_bezeichnung?: string
          p_einzugstag: string
        }
        Returns: string
      }
      einzug_vorschau: {
        Args: {
          p_arten?: Database["public"]["Enums"]["forderungsart"][]
          p_einzugstag: string
        }
        Returns: {
          anzahl: number
          grund: string
          name: string
          personen: string[]
          summe_cent: number
          zahler_id: string
        }[]
      }
      entnahme_buchen: {
        Args: { p_getraenk: string; p_menge?: number }
        Returns: string
      }
      entnahme_buchen_fuer: {
        Args: { p_getraenk: string; p_menge?: number; p_person: string }
        Returns: string
      }
      entnahme_stornieren: {
        Args: { p_grund?: string; p_id: string }
        Returns: undefined
      }
      entnahmen_zur_forderung: {
        Args: { p_forderung: string }
        Returns: {
          angelegt_am: string
          einzelpreis_cent: number
          forderung_id: string
          getraenk_name: string
          id: string
          kiosk_geraet: string
          menge: number
          quelle: Database["public"]["Enums"]["entnahmequelle"]
          storniert_am: string
          summe_cent: number
        }[]
      }
      forderung_akte: { Args: { p_forderung: string }; Returns: Json }
      forderung_anlegen: {
        Args: {
          p_angaben?: Json
          p_art: Database["public"]["Enums"]["forderungsart"]
          p_betrag_cent: number
          p_bezeichnung: string
          p_person: string
        }
        Returns: string
      }
      forderung_erlassen: {
        Args: { p_forderung: string; p_grund: string }
        Returns: undefined
      }
      forderung_stornieren: {
        Args: { p_forderung: string; p_grund: string }
        Returns: undefined
      }
      forderungen_erlassen: {
        Args: { p_forderungen: string[]; p_grund: string }
        Returns: number
      }
      forderungen_summen: {
        Args: { p_filter?: Json }
        Returns: {
          anzahl: number
          ohne_mandat: number
          stand: string
          summe_cent: number
          zahler: number
        }[]
      }
      forderungen_uebersicht: { Args: { p_filter?: Json }; Returns: Json }
      getraenk_aktiv_setzen: {
        Args: { p_aktiv: boolean; p_id: string }
        Returns: number
      }
      getraenk_speichern: {
        Args: {
          p_beschreibung: string
          p_id: string
          p_kategorie: Database["public"]["Enums"]["getraenkekategorie"]
          p_name: string
          p_position?: number
          p_preis_cent?: number
        }
        Returns: string
      }
      getraenke_sortieren: { Args: { p_ids: string[] }; Returns: number }
      getraenke_uebersicht: {
        Args: never
        Returns: {
          aktiv: boolean
          beschreibung: string
          entnahmen: number
          entnahmen_offen: number
          id: string
          kategorie: Database["public"]["Enums"]["getraenkekategorie"]
          naechster_preis_ab: string
          naechster_preis_cent: number
          name: string
          position: number
          preis_ab: string
          preis_cent: number
        }[]
      }
      getraenkekarte: {
        Args: never
        Returns: {
          beschreibung: string
          id: string
          kategorie: Database["public"]["Enums"]["getraenkekategorie"]
          name: string
          position: number
          preis_cent: number
          storno_minuten: number
        }[]
      }
      getraenkemonate: {
        Args: { p_anzahl?: number }
        Returns: {
          abgerechnet_am: string
          entnahmen: number
          forderungen: number
          monat: string
          offen: number
          offen_cent: number
          personen: number
          summe_cent: number
        }[]
      }
      getraenkepreis_entfernen: {
        Args: { p_getraenk: string; p_gueltig_ab: string }
        Returns: undefined
      }
      getraenkepreis_setzen: {
        Args: {
          p_getraenk: string
          p_gueltig_ab?: string
          p_preis_cent: number
        }
        Returns: number
      }
      getraenkepreis_verlauf: {
        Args: { p_getraenk: string }
        Returns: {
          aktuell: boolean
          geplant: boolean
          gueltig_ab: string
          preis_cent: number
        }[]
      }
      ich: { Args: never; Returns: Json }
      idee_stimme_setzen: {
        Args: { p_dafuer: boolean; p_id: string }
        Returns: number
      }
      ideen: {
        Args: { p_sortierung?: string }
        Returns: {
          angelegt_am: string
          beschreibung: string
          id: string
          ist_eigene: boolean
          meine_stimme: boolean
          stimmen: number
          titel: string
        }[]
      }
      ist_testadresse: { Args: { p_email: string }; Returns: boolean }
      kind_zugang_pausieren: {
        Args: { p_pausiert: boolean }
        Returns: undefined
      }
      kind_zugang_vorbereiten: { Args: { p_email: string }; Returns: undefined }
      kinderzugang_pausieren: {
        Args: { p_pausiert: boolean; p_person_id: string }
        Returns: undefined
      }
      kiosk_geraet_aktiv_setzen: {
        Args: { p_aktiv: boolean; p_id: string }
        Returns: undefined
      }
      kiosk_geraet_anlegen: {
        Args: { p_anmeldung: string; p_name: string; p_ort?: string }
        Returns: string
      }
      kiosk_geraet_speichern: {
        Args: { p_id: string; p_name: string; p_ort?: string }
        Returns: undefined
      }
      kiosk_geraete: {
        Args: never
        Returns: {
          aktiv: boolean
          angelegt_am: string
          entnahmen_30_tage: number
          id: string
          name: string
          ort: string
          zuletzt_gesehen_am: string
        }[]
      }
      klaerungen: { Args: never; Returns: Json }
      konto_loeschen: { Args: { p_bestaetigung: string }; Returns: undefined }
      konto_loeschen_pruefen: { Args: never; Returns: string[] }
      konto_loeschen_verwaltung: {
        Args: { p_grund?: string; p_person_id: string }
        Returns: undefined
      }
      kuendigen: { Args: { p_grund?: string }; Returns: undefined }
      kuendigung_bestaetigen: {
        Args: { p_mitgliedschaft_id: string }
        Returns: undefined
      }
      kuendigung_zuruecknehmen: { Args: never; Returns: undefined }
      lastschrift_verwerfen: { Args: { p_id: string }; Returns: undefined }
      mails_abholen: {
        Args: { p_limit?: number }
        Returns: {
          eintraege: Json
          email: string
          empfaenger_id: string
          ids: string[]
          vorname: string
        }[]
      }
      mails_freigeben: { Args: { p_ids: string[] }; Returns: number }
      mandat_entsperren: { Args: { p_id: string }; Returns: undefined }
      mandat_erfassen: {
        Args: {
          p_erteilt_am: string
          p_iban: string
          p_inhaber: string
          p_person: string
        }
        Returns: string
      }
      mandat_erteilen: {
        Args: { p_iban: string; p_inhaber: string; p_zustimmung: boolean }
        Returns: string
      }
      mandat_sperren: {
        Args: { p_grund: string; p_id: string }
        Returns: undefined
      }
      mandat_vorschau: { Args: never; Returns: Json }
      mandat_widerrufen: {
        Args: { p_am?: string; p_id: string }
        Returns: undefined
      }
      mein_arbeitsdienst: {
        Args: { p_jahr?: number }
        Returns: {
          abgerechnet: boolean
          betrag_cent: number
          fehlend: number
          forderung_id: string
          ist: number
          jahr: number
          soll: number
        }[]
      }
      mein_beitrag: { Args: never; Returns: Json }
      mein_kontingent: {
        Args: never
        Returns: {
          belegt: number
          erlaubt: number
        }[]
      }
      mein_mandat: { Args: never; Returns: Json }
      mein_onboarding: { Args: never; Returns: Json }
      mein_profil: { Args: never; Returns: Json }
      mein_wartelistenplatz: {
        Args: { p_veranstaltung: string }
        Returns: number
      }
      meine_antraege: {
        Args: never
        Returns: {
          antrag_id: string
          antragsperson_id: string
          eingegangen_am: string
          entschieden_am: string
          ist_antragsteller: boolean
          nachname: string
          nachricht: string
          person_id: string
          stand: Database["public"]["Enums"]["antragsstand"]
          vorname: string
          wird_mitglied: boolean
        }[]
      }
      meine_arbeitsstunden: {
        Args: { p_jahr?: number }
        Returns: {
          beschreibung: string
          id: string
          stunden: number
          tag: string
          veranstaltung_id: string
        }[]
      }
      meine_benachrichtigungen: {
        Args: { p_limit?: number }
        Returns: {
          angelegt_am: string
          art: string
          belegung_id: string
          betrifft_id: string
          betrifft_name: string
          betrifft_vorname: string
          gelesen_am: string
          gruppe: string
          id: string
          text: string
          titel: string
          veranstaltung_id: string
        }[]
      }
      meine_buchungen: {
        Args: { p_ab?: string }
        Returns: {
          art_name: string
          art_schluessel: string
          beginn: string
          belegung_id: string
          bin_bucher: boolean
          bucher_name: string
          ende: string
          platz_name: string
          sorte: Database["public"]["Enums"]["belegungssorte"]
          spieler: string[]
          titel: string
        }[]
      }
      meine_entnahmen: {
        Args: { p_monat?: string }
        Returns: {
          angelegt_am: string
          einzelpreis_cent: number
          forderung_id: string
          getraenk_name: string
          id: string
          menge: number
          quelle: Database["public"]["Enums"]["entnahmequelle"]
          stornierbar_bis: string
          storniert_am: string
          summe_cent: number
        }[]
      }
      meine_forderungen: { Args: never; Returns: Json }
      meine_getraenke_summe: {
        Args: { p_monat?: string }
        Returns: {
          getraenk_name: string
          menge: number
          summe_cent: number
        }[]
      }
      meine_lastschriften: { Args: never; Returns: Json }
      meine_merkmale: {
        Args: never
        Returns: {
          beschreibung: string
          code: string
          darf_ich: boolean
          einwilligung: boolean
          gesetzt_am: string
          gesetzt_von: string
          mehrfach: boolean
          name: string
          option_bezeichnung: string
          option_wert: string
          optionen: Json
          selbst_aenderbar: boolean
          textwert: string
          wertart: Database["public"]["Enums"]["wertart"]
        }[]
      }
      meine_ungelesenen: { Args: never; Returns: number }
      meine_zustimmungen: {
        Args: never
        Returns: {
          code: string
          fassung: number
          gilt_fuer: Database["public"]["Enums"]["rechtstext_kreis"]
          offen: boolean
          titel: string
          zugestimmt_am: string
          zugestimmt_von: string
        }[]
      }
      merkmal_entfernen: {
        Args: { p_code: string; p_option?: string }
        Returns: undefined
      }
      merkmal_entfernen_verwaltung: {
        Args: { p_code: string; p_option?: string; p_person_id: string }
        Returns: undefined
      }
      merkmal_setzen: {
        Args: { p_code: string; p_option?: string; p_textwert?: string }
        Returns: undefined
      }
      merkmal_setzen_verwaltung: {
        Args: {
          p_code: string
          p_option?: string
          p_person_id: string
          p_textwert?: string
        }
        Returns: undefined
      }
      merkmale_verwaltung: {
        Args: { p_person_id: string }
        Returns: {
          beschreibung: string
          code: string
          darf_ich: boolean
          einwilligung: boolean
          gesetzt_am: string
          gesetzt_von: string
          mehrfach: boolean
          name: string
          option_bezeichnung: string
          option_wert: string
          optionen: Json
          selbst_aenderbar: boolean
          textwert: string
          wertart: Database["public"]["Enums"]["wertart"]
        }[]
      }
      merkmalsart_loeschen: { Args: { p_code: string }; Returns: undefined }
      merkmalsart_speichern: {
        Args: {
          p_aktiv?: boolean
          p_beschreibung: string
          p_code: string
          p_einwilligung?: boolean
          p_mehrfach?: boolean
          p_name: string
          p_reihenfolge?: number
          p_selbst_aenderbar?: boolean
          p_wertart?: Database["public"]["Enums"]["wertart"]
        }
        Returns: string
      }
      merkmalsoptionen_setzen: {
        Args: { p_merkmalsart_id: string; p_optionen: Json }
        Returns: number
      }
      mitgliedschaft_aendern: {
        Args: { p_aenderung: Json; p_id: string }
        Returns: undefined
      }
      mitgliedschaft_anlegen: {
        Args: {
          p_beginn: string
          p_beitragsart_id: string
          p_person_id: string
          p_zahler_id?: string
        }
        Returns: string
      }
      mitgliedschaft_beenden: {
        Args: { p_ende: string; p_grund?: string; p_id: string }
        Returns: undefined
      }
      mitgliedschaft_ende_aufheben: {
        Args: { p_id: string }
        Returns: undefined
      }
      monatslauf_jetzt: { Args: never; Returns: undefined }
      naechster_einzugstag: { Args: never; Returns: string }
      notiz_anlegen: {
        Args: { p_person_id: string; p_text: string }
        Returns: string
      }
      notiz_loeschen: { Args: { p_id: string }; Returns: undefined }
      notizen: {
        Args: { p_person_id: string }
        Returns: {
          angelegt_am: string
          id: string
          text: string
          verfasser_name: string
          verfasst_von: string
        }[]
      }
      offene_spiele: {
        Args: { p_bis?: string; p_von?: string }
        Returns: {
          art_name: string
          art_schluessel: string
          beginn: string
          belegung_id: string
          bin_dabei: boolean
          bucher_id: string
          bucher_name: string
          ende: string
          frei: number
          fuer: Database["public"]["Enums"]["geschlecht"]
          ist_eigene: boolean
          lk_bis: number
          lk_von: number
          platz_name: string
          spieler: string[]
        }[]
      }
      ohne_mandat: { Args: never; Returns: Json }
      onboarding_abschliessen: { Args: never; Returns: string }
      onboarding_stammdaten_speichern: {
        Args: { p_daten: Json }
        Returns: undefined
      }
      person_aendern: { Args: { p_aenderung: Json }; Returns: undefined }
      person_aendern_verwaltung: {
        Args: { p_aenderung: Json; p_person_id: string }
        Returns: undefined
      }
      person_akte: { Args: { p_person_id: string }; Returns: Json }
      person_anlegen: {
        Args: { p_daten: Json; p_mitgliedschaft?: Json }
        Returns: string
      }
      person_belegungen: {
        Args: { p_person: string }
        Returns: {
          angelegt_am: string
          art_name: string
          art_schluessel: string
          beginn: string
          belegung_id: string
          bucher_name: string
          ende: string
          gaeste: string[]
          ist_bucher: boolean
          platz_name: string
          sorte: Database["public"]["Enums"]["belegungssorte"]
          spieler: string[]
          titel: string
        }[]
      }
      person_finanzen: { Args: { p_person: string }; Returns: Json }
      person_fuer_anmeldung: {
        Args: { p_person_id: string }
        Returns: {
          auth_user_id: string
          email: string
          geloescht: boolean
          gesperrt: boolean
          id: string
          name: string
        }[]
      }
      person_sperren: {
        Args: { p_gesperrt: boolean; p_person_id: string }
        Returns: undefined
      }
      personen_anzahl: {
        Args: { p_filter?: string; p_suche?: string }
        Returns: number
      }
      personen_uebersicht: {
        Args: { p_filter?: string; p_limit?: number; p_suche?: string }
        Returns: {
          beginn: string
          email: string
          ende: string
          geburtsdatum: string
          gesperrt: boolean
          hat_zugang: boolean
          id: string
          nachname: string
          nummer: string
          rollen: Database["public"]["Enums"]["rolle"][]
          stand: string
          volle_rechte: boolean
          vorname: string
        }[]
      }
      pfand_erledigen: {
        Args: { p_mitgliedschaft_id: string }
        Returns: undefined
      }
      pfand_hinweise: {
        Args: never
        Returns: {
          art: string
          betrag_cent: number
          mitgliedschaft_id: string
          name: string
          nummer: string
          person_id: string
          seit: string
          zahler_id: string
          zahler_name: string
        }[]
      }
      plaetze_aktiv: {
        Args: never
        Returns: {
          id: string
          kurzname: string
          name: string
          position: number
          zusatz: string
        }[]
      }
      plaetze_sortieren: { Args: { p_ids: string[] }; Returns: number }
      plaetze_uebersicht: {
        Args: never
        Returns: {
          aktiv: boolean
          id: string
          kurzname: string
          name: string
          offene_belegungen: number
          position: number
          zusatz: string
        }[]
      }
      platz_aktiv_setzen: {
        Args: { p_aktiv: boolean; p_id: string }
        Returns: number
      }
      platz_speichern: {
        Args: {
          p_id: string
          p_kurzname: string
          p_name: string
          p_position?: number
          p_zusatz?: string
        }
        Returns: string
      }
      push_geraet_abmelden: { Args: { p_token: string }; Returns: boolean }
      push_geraet_aktiv: { Args: { p_token: string }; Returns: boolean }
      push_geraet_anmelden: {
        Args: {
          p_anbieter: string
          p_geraetename?: string
          p_plattform: string
          p_token: string
        }
        Returns: undefined
      }
      push_geraet_stilllegen: { Args: { p_token: string }; Returns: undefined }
      pushes_abholen: {
        Args: { p_limit?: number }
        Returns: {
          eintraege: Json
          empfaenger_id: string
          geraete: Json
          ids: string[]
        }[]
      }
      pushes_freigeben: { Args: { p_ids: string[] }; Returns: number }
      rechtstext_aendern: {
        Args: { p_id: string; p_text_md: string; p_titel: string }
        Returns: undefined
      }
      rechtstext_anlegen: {
        Args: {
          p_code: string
          p_gilt_fuer?: Database["public"]["Enums"]["rechtstext_kreis"]
          p_text_md: string
          p_titel: string
        }
        Returns: string
      }
      rechtstexte_zustimmen: { Args: { p_codes: string[] }; Returns: undefined }
      rolle_setzen: {
        Args: {
          p_erteilt: boolean
          p_person_id: string
          p_rolle: Database["public"]["Enums"]["rolle"]
        }
        Returns: undefined
      }
      rueckgabe_aufloesen: {
        Args: {
          p_folge: Database["public"]["Enums"]["rueckgabefolge"]
          p_id: string
          p_weg?: Database["public"]["Enums"]["zahlungsweg"]
        }
        Returns: undefined
      }
      rueckgabe_erfassen: {
        Args: { p_angaben: Json; p_lastschrift: string }
        Returns: string
      }
      rueckmeldung_anlegen: {
        Args: {
          p_art: Database["public"]["Enums"]["rueckmeldungsart"]
          p_beschreibung?: string
          p_plattform?: string
          p_titel: string
          p_version?: string
        }
        Returns: string
      }
      rueckmeldung_entfernen: { Args: { p_id: string }; Returns: undefined }
      rueckmeldungen_uebersicht: {
        Args: { p_art?: Database["public"]["Enums"]["rueckmeldungsart"] }
        Returns: {
          angelegt_am: string
          app_version: string
          art: Database["public"]["Enums"]["rueckmeldungsart"]
          beschreibung: string
          id: string
          person_id: string
          person_name: string
          plattform: string
          stimmen: number
          titel: string
        }[]
      }
      schluessel_setzen: {
        Args: {
          p_mitgliedschaft_id: string
          p_ohne_forderung?: boolean
          p_schluessel: boolean
        }
        Returns: undefined
      }
      serie_aendern: {
        Args: {
          p_beginn: string
          p_ende: string
          p_gueltig_bis?: string
          p_id: string
          p_titel: string
          p_verdraengen?: boolean
        }
        Returns: {
          abgesagt: number
          angelegt: number
          verdraengt: number
        }[]
      }
      serie_anlegen: {
        Args: {
          p_art: string
          p_beginn: string
          p_ende: string
          p_gueltig_ab: string
          p_gueltig_bis: string
          p_platz: string
          p_titel: string
          p_verdraengen?: boolean
          p_wochentag: number
        }
        Returns: {
          angelegt: number
          serie_id: string
          verdraengt: number
        }[]
      }
      serie_beenden: { Args: { p_ab?: string; p_id: string }; Returns: number }
      serie_vorschau: {
        Args: {
          p_beginn: string
          p_ende: string
          p_gueltig_ab: string
          p_gueltig_bis: string
          p_platz: string
          p_wochentag: number
        }
        Returns: {
          beginn: string
          belegt_von: string
          belegung_id: string
          ende: string
          sorte: Database["public"]["Enums"]["belegungssorte"]
        }[]
      }
      serien_uebersicht: {
        Args: never
        Returns: {
          art_name: string
          beginn: string
          ende: string
          gueltig_ab: string
          gueltig_bis: string
          id: string
          kuenftige: number
          platz_name: string
          titel: string
          wochentag: number
        }[]
      }
      serientermin_absagen: {
        Args: { p_grund?: string; p_id: string }
        Returns: undefined
      }
      sperrung_aendern: {
        Args: {
          p_art: string
          p_bis: string
          p_id: string
          p_plaetze: string[]
          p_titel?: string
          p_verdraengen?: boolean
          p_von: string
        }
        Returns: {
          angelegt: number
          verdraengt: number
        }[]
      }
      sperrung_anlegen: {
        Args: {
          p_art: string
          p_bis: string
          p_plaetze: string[]
          p_titel?: string
          p_verdraengen?: boolean
          p_von: string
        }
        Returns: {
          angelegt: number
          verdraengt: number
        }[]
      }
      sperrung_aufheben: {
        Args: { p_grund?: string; p_id: string }
        Returns: undefined
      }
      sperrungen_uebersicht: {
        Args: { p_bis?: string }
        Returns: {
          art_name: string
          art_position: number
          art_schluessel: string
          beginn: string
          ende: string
          ids: string[]
          plaetze: string[]
          platz_ids: string[]
          titel: string
        }[]
      }
      tagesplan: {
        Args: { p_tag: string }
        Returns: {
          art_name: string
          art_schluessel: string
          beginn: string
          belegung_id: string
          bin_dabei: boolean
          bucher_id: string
          bucher_name: string
          ende: string
          frei: number
          gaeste: string[]
          ist_eigene: boolean
          platz_id: string
          serie_id: string
          sorte: Database["public"]["Enums"]["belegungssorte"]
          spieler: string[]
          spieler_ids: string[]
          suche_fuer: Database["public"]["Enums"]["geschlecht"]
          suche_lk_bis: number
          suche_lk_von: number
          sucht_mitspieler: boolean
          titel: string
        }[]
      }
      theke_melden: { Args: never; Returns: undefined }
      veranstaltung_abmelden: {
        Args: { p_veranstaltung: string }
        Returns: undefined
      }
      veranstaltung_absagen: {
        Args: { p_id: string }
        Returns: {
          storniert: number
          verbleibend: number
        }[]
      }
      veranstaltung_ankuendigen: { Args: { p_id: string }; Returns: number }
      veranstaltung_anmelden: {
        Args: {
          p_begleitpersonen?: number
          p_bemerkung?: string
          p_veranstaltung: string
        }
        Returns: Database["public"]["Enums"]["anmeldestand"]
      }
      veranstaltung_loeschen: { Args: { p_id: string }; Returns: undefined }
      veranstaltung_speichern: {
        Args: {
          p_anmeldeschluss: string
          p_art: Database["public"]["Enums"]["veranstaltungsart"]
          p_beginn: string
          p_begleitpersonen_erlaubt: boolean
          p_beschreibung: string
          p_ende: string
          p_gebuehr_cent: number
          p_id: string
          p_mit_anmeldung: boolean
          p_ort: string
          p_plaetze: number
          p_stunden: number
          p_titel: string
          p_veroeffentlichen?: boolean
        }
        Returns: string
      }
      veranstaltung_teilnehmer: {
        Args: { p_veranstaltung: string }
        Returns: {
          abgemeldet_am: string
          angemeldet_am: string
          anmeldung_id: string
          begleitpersonen: number
          bemerkung: string
          bestaetigt_am: string
          forderung_cent: number
          forderung_id: string
          forderung_stand: string
          name: string
          person_id: string
          stand: Database["public"]["Enums"]["anmeldestand"]
          stunden: number
          wartend_seit: string
        }[]
      }
      veranstaltung_veroeffentlichen: {
        Args: { p_id: string }
        Returns: undefined
      }
      veranstaltungen_fuer_mich: {
        Args: never
        Returns: {
          anmeldeschluss: string
          art: Database["public"]["Enums"]["veranstaltungsart"]
          beginn: string
          begleitpersonen_erlaubt: boolean
          beschreibung: string
          ende: string
          gebuehr_cent: number
          id: string
          mein_stand: Database["public"]["Enums"]["anmeldestand"]
          meine_begleitpersonen: number
          meine_bemerkung: string
          meine_forderung_id: string
          meine_forderung_stand: string
          meine_gebuehr_cent: number
          meine_stunden: number
          mit_anmeldung: boolean
          ort: string
          personen: number
          plaetze: number
          stand: Database["public"]["Enums"]["veranstaltungsstand"]
          stunden: number
          titel: string
          warteliste: number
        }[]
      }
      veranstaltungen_uebersicht: {
        Args: never
        Returns: {
          abgemeldet: number
          abgesagt_am: string
          angekuendigt_am: string
          angelegt_am: string
          anmeldeschluss: string
          anmeldungen: number
          art: Database["public"]["Enums"]["veranstaltungsart"]
          beginn: string
          begleitpersonen: number
          begleitpersonen_erlaubt: boolean
          beschreibung: string
          bestaetigt: number
          ende: string
          erinnert_am: string
          forderungen: number
          forderungen_cent: number
          gebuehr_cent: number
          gebuehren_am: string
          id: string
          mit_anmeldung: boolean
          offen: number
          offen_cent: number
          ort: string
          personen: number
          plaetze: number
          stand: Database["public"]["Enums"]["veranstaltungsstand"]
          stunden: number
          titel: string
          veroeffentlicht_am: string
          warteliste: number
        }[]
      }
      vertretung_beenden: { Args: { p_id: string }; Returns: undefined }
      vertretung_setzen: {
        Args: { p_vertretene_id: string; p_vertreter_id: string }
        Returns: string
      }
      verzeichnis: {
        Args: { p_suche?: string }
        Returns: {
          id: string
          nachname: string
          vorname: string
        }[]
      }
      zahlen_beenden: { Args: { p_person: string }; Returns: undefined }
      zahler_setzen: {
        Args: { p_mitgliedschaft: string; p_zahler: string }
        Returns: undefined
      }
      zahlung_erfassen: {
        Args: {
          p_datum?: string
          p_forderung: string
          p_notiz?: string
          p_weg: Database["public"]["Enums"]["zahlungsweg"]
        }
        Returns: undefined
      }
      zahlung_zuruecknehmen: {
        Args: { p_forderung: string; p_grund: string }
        Returns: undefined
      }
      zahlungen_erfassen: {
        Args: {
          p_datum?: string
          p_forderungen: string[]
          p_notiz?: string
          p_weg: Database["public"]["Enums"]["zahlungsweg"]
        }
        Returns: number
      }
      zugang_protokollieren: {
        Args: { p_ereignis: string; p_person_id: string }
        Returns: undefined
      }
      zugang_versand_gescheitert: {
        Args: {
          p_eingeladen_am: string
          p_ereignis: string
          p_grund?: string
          p_person_id: string
        }
        Returns: undefined
      }
    }
    Enums: {
      anmeldestand: "angemeldet" | "wartend" | "abgemeldet"
      anrede: "frau" | "herr" | "keine"
      antragsstand: "neu" | "angenommen" | "abgelehnt"
      belegungssorte: "buchung" | "sperrung"
      einzugsstand:
        | "entwurf"
        | "datei_erzeugt"
        | "eingereicht"
        | "abgeschlossen"
        | "abgebrochen"
      entnahmequelle: "app" | "theke" | "verwaltung"
      forderungsart:
        | "beitrag"
        | "schluesselpfand"
        | "getraenke"
        | "gastgebuehr"
        | "veranstaltung"
        | "arbeitsdienst"
        | "bankgebuehr"
        | "sonstiges"
      gemeinschaftsart: "keine" | "paar"
      geschlecht: "weiblich" | "maennlich" | "divers"
      getraenkekategorie: "getraenk" | "speise" | "sonstiges"
      herkunft: "app" | "ebusy"
      lastschriftstand:
        | "geplant"
        | "eingereicht"
        | "eingezogen"
        | "zurueckgegeben"
        | "verworfen"
      mandatsstand: "aktiv" | "gesperrt" | "widerrufen" | "erloschen"
      rechtstext_kreis: "alle" | "mitglieder"
      rolle: "vorstand" | "app_admin" | "platzwart"
      rueckgabefolge: "erneut" | "bezahlt" | "storniert" | "melden"
      rueckmeldungsart: "idee" | "fehler"
      spielrecht: "keins" | "eigener_verein" | "zweitverein"
      veranstaltungsart: "fest" | "termin" | "arbeitseinsatz"
      veranstaltungsstand: "entwurf" | "veroeffentlicht" | "abgesagt"
      vertretungsart: "erziehungsberechtigt"
      wertart: "liste" | "text" | "datum" | "ja_nein" | "zahl"
      zahlungsquelle: "lastschrift" | "rueckgabe" | "hand"
      zahlungsweg: "lastschrift" | "ueberweisung" | "bar" | "erlass"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  graphql_public: {
    Enums: {},
  },
  public: {
    Enums: {
      anmeldestand: ["angemeldet", "wartend", "abgemeldet"],
      anrede: ["frau", "herr", "keine"],
      antragsstand: ["neu", "angenommen", "abgelehnt"],
      belegungssorte: ["buchung", "sperrung"],
      einzugsstand: [
        "entwurf",
        "datei_erzeugt",
        "eingereicht",
        "abgeschlossen",
        "abgebrochen",
      ],
      entnahmequelle: ["app", "theke", "verwaltung"],
      forderungsart: [
        "beitrag",
        "schluesselpfand",
        "getraenke",
        "gastgebuehr",
        "veranstaltung",
        "arbeitsdienst",
        "bankgebuehr",
        "sonstiges",
      ],
      gemeinschaftsart: ["keine", "paar"],
      geschlecht: ["weiblich", "maennlich", "divers"],
      getraenkekategorie: ["getraenk", "speise", "sonstiges"],
      herkunft: ["app", "ebusy"],
      lastschriftstand: [
        "geplant",
        "eingereicht",
        "eingezogen",
        "zurueckgegeben",
        "verworfen",
      ],
      mandatsstand: ["aktiv", "gesperrt", "widerrufen", "erloschen"],
      rechtstext_kreis: ["alle", "mitglieder"],
      rolle: ["vorstand", "app_admin", "platzwart"],
      rueckgabefolge: ["erneut", "bezahlt", "storniert", "melden"],
      rueckmeldungsart: ["idee", "fehler"],
      spielrecht: ["keins", "eigener_verein", "zweitverein"],
      veranstaltungsart: ["fest", "termin", "arbeitseinsatz"],
      veranstaltungsstand: ["entwurf", "veroeffentlicht", "abgesagt"],
      vertretungsart: ["erziehungsberechtigt"],
      wertart: ["liste", "text", "datum", "ja_nein", "zahl"],
      zahlungsquelle: ["lastschrift", "rueckgabe", "hand"],
      zahlungsweg: ["lastschrift", "ueberweisung", "bar", "erlass"],
    },
  },
} as const

