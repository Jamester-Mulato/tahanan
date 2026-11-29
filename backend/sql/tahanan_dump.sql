--
-- PostgreSQL database dump
--

\restrict ygRwJvbQUMkms9A1qDKXCBXJENRFGB1pMxpCvFDAebg1VTbIVzYhETXDwodU75Z

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- Name: announcement_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.announcement_status AS ENUM (
    'draft',
    'published',
    'archived'
);


--
-- Name: concern_category; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.concern_category AS ENUM (
    'maintenance',
    'utilities',
    'cleanliness',
    'security',
    'noise',
    'other'
);


--
-- Name: concern_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.concern_status AS ENUM (
    'unread',
    'pending',
    'resolved'
);


--
-- Name: membership_role; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.membership_role AS ENUM (
    'owner',
    'tenant'
);


--
-- Name: membership_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.membership_status AS ENUM (
    'active',
    'removed'
);


--
-- Name: monthly_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.monthly_status AS ENUM (
    'paid',
    'partial',
    'unpaid'
);


--
-- Name: room_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE public.room_status AS ENUM (
    'active',
    'archived'
);


--
-- Name: prevent_auth_events_change(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.prevent_auth_events_change() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    RAISE EXCEPTION 'auth_events is append-only';
END;
$$;


--
-- Name: set_updated_at(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.set_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;


--
-- Name: validate_monthly_status_house(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.validate_monthly_status_house() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    tenant_house UUID;
    year_house UUID;
BEGIN
    SELECT boarding_house_id INTO tenant_house FROM tenants WHERE id = NEW.tenant_id;
    SELECT boarding_house_id INTO year_house FROM academic_years WHERE id = NEW.academic_year_id;
    IF tenant_house IS NULL OR year_house IS NULL
       OR tenant_house <> NEW.boarding_house_id
       OR year_house <> NEW.boarding_house_id THEN
        RAISE EXCEPTION 'Monthly status references different boarding houses';
    END IF;
    RETURN NEW;
END;
$$;


--
-- Name: validate_owner_membership(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.validate_owner_membership() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    canonical_owner UUID;
BEGIN
    IF NEW.role = 'owner' THEN
        SELECT owner_user_id INTO canonical_owner FROM boarding_houses WHERE id = NEW.boarding_house_id;
        IF canonical_owner IS NULL OR canonical_owner <> NEW.user_id THEN
            RAISE EXCEPTION 'Only the boarding house owner can have owner membership';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;


--
-- Name: validate_room_capacity_change(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.validate_room_capacity_change() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    occupied INTEGER;
BEGIN
    IF NEW.capacity < OLD.capacity THEN
        SELECT COUNT(*) INTO occupied
          FROM tenant_room_assignments
         WHERE room_id = NEW.id AND ended_at IS NULL;
        IF occupied > NEW.capacity THEN
            RAISE EXCEPTION 'Cannot set capacity to %: room currently has % tenants', NEW.capacity, occupied;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;


--
-- Name: validate_tenant_account_association(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.validate_tenant_account_association() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    tenant_house UUID;
    member_ok BOOLEAN;
BEGIN
    SELECT boarding_house_id INTO tenant_house FROM tenants WHERE id = NEW.tenant_id;
    IF tenant_house IS NULL OR tenant_house <> NEW.boarding_house_id THEN
        RAISE EXCEPTION 'Tenant association must stay inside one boarding house';
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM boarding_house_memberships m
         WHERE m.boarding_house_id = NEW.boarding_house_id
           AND m.user_id = NEW.user_id
           AND m.role = 'tenant'
           AND m.status = 'active'
    ) INTO member_ok;

    IF NOT member_ok THEN
        RAISE EXCEPTION 'Google account must be an active tenant member before association';
    END IF;
    RETURN NEW;
END;
$$;


--
-- Name: validate_tenant_room_assignment(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.validate_tenant_room_assignment() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    tenant_house UUID;
    room_house UUID;
    room_capacity INTEGER;
    active_count INTEGER;
BEGIN
    SELECT boarding_house_id INTO tenant_house FROM tenants WHERE id = NEW.tenant_id;
    SELECT boarding_house_id, capacity INTO room_house, room_capacity
      FROM rooms
     WHERE id = NEW.room_id AND status = 'active'
     FOR UPDATE;

    IF tenant_house IS NULL THEN
        RAISE EXCEPTION 'Tenant % does not exist', NEW.tenant_id;
    END IF;
    IF room_house IS NULL THEN
        RAISE EXCEPTION 'Room % does not exist or is archived', NEW.room_id;
    END IF;
    IF tenant_house <> room_house THEN
        RAISE EXCEPTION 'Tenant and room belong to different boarding houses';
    END IF;

    IF NEW.ended_at IS NULL THEN
        SELECT COUNT(*) INTO active_count
          FROM tenant_room_assignments tra
         WHERE tra.room_id = NEW.room_id
           AND tra.ended_at IS NULL
           AND tra.id <> COALESCE(NEW.id, '00000000-0000-0000-0000-000000000000'::uuid);

        IF active_count >= room_capacity THEN
            RAISE EXCEPTION 'Room % is full (%/% capacity)', NEW.room_id, active_count, room_capacity;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: academic_years; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.academic_years (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    boarding_house_id uuid NOT NULL,
    name text NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_academic_year_dates CHECK ((ends_on > starts_on)),
    CONSTRAINT chk_academic_year_name CHECK (((length(TRIM(BOTH FROM name)) >= 4) AND (length(TRIM(BOTH FROM name)) <= 30)))
);


--
-- Name: admin_audit; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.admin_audit (
    id bigint NOT NULL,
    admin_user_id uuid,
    action text NOT NULL,
    target text,
    details jsonb,
    ip_address text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: admin_audit_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.admin_audit_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: admin_audit_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.admin_audit_id_seq OWNED BY public.admin_audit.id;


--
-- Name: announcements; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.announcements (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    boarding_house_id uuid NOT NULL,
    author_user_id uuid NOT NULL,
    title text NOT NULL,
    message text NOT NULL,
    status public.announcement_status DEFAULT 'published'::public.announcement_status NOT NULL,
    published_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_announcement_message CHECK (((length(TRIM(BOTH FROM message)) >= 1) AND (length(TRIM(BOTH FROM message)) <= 10000))),
    CONSTRAINT chk_announcement_publish_state CHECK ((((status = 'published'::public.announcement_status) AND (published_at IS NOT NULL)) OR (status = ANY (ARRAY['draft'::public.announcement_status, 'archived'::public.announcement_status])))),
    CONSTRAINT chk_announcement_title CHECK (((length(TRIM(BOTH FROM title)) >= 1) AND (length(TRIM(BOTH FROM title)) <= 200)))
);


--
-- Name: app_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.app_settings (
    key text NOT NULL,
    value text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: auth_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auth_events (
    id bigint NOT NULL,
    event_type text NOT NULL,
    user_id uuid,
    email text,
    ip_address text,
    user_agent text,
    details jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    username_typed text
);


--
-- Name: auth_events_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.auth_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: auth_events_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.auth_events_id_seq OWNED BY public.auth_events.id;


--
-- Name: auth_refresh_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auth_refresh_tokens (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    token_hash text NOT NULL,
    device_name text,
    ip_address text,
    user_agent text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_used_at timestamp with time zone,
    expires_at timestamp with time zone NOT NULL,
    revoked_at timestamp with time zone
);


--
-- Name: boarding_house_memberships; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.boarding_house_memberships (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    boarding_house_id uuid NOT NULL,
    user_id uuid NOT NULL,
    role public.membership_role NOT NULL,
    status public.membership_status DEFAULT 'active'::public.membership_status NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL,
    removed_at timestamp with time zone,
    removed_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_membership_removed CHECK ((((status = 'active'::public.membership_status) AND (removed_at IS NULL)) OR ((status = 'removed'::public.membership_status) AND (removed_at IS NOT NULL))))
);


--
-- Name: boarding_houses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.boarding_houses (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    owner_user_id uuid NOT NULL,
    name text NOT NULL,
    domain text NOT NULL,
    join_key text NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_bh_domain CHECK ((domain ~ '^[a-z0-9][a-z0-9-]{2,59}$'::text)),
    CONSTRAINT chk_bh_join_key CHECK (((length(TRIM(BOTH FROM join_key)) >= 6) AND (length(TRIM(BOTH FROM join_key)) <= 64))),
    CONSTRAINT chk_bh_name CHECK (((length(TRIM(BOTH FROM name)) >= 2) AND (length(TRIM(BOTH FROM name)) <= 120)))
);


--
-- Name: client_error_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.client_error_logs (
    id bigint NOT NULL,
    user_id uuid,
    username text,
    platform text,
    app_version text,
    message text NOT NULL,
    stack text,
    screen text,
    extra jsonb,
    ip_address text,
    user_agent text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: client_error_logs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.client_error_logs_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: client_error_logs_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.client_error_logs_id_seq OWNED BY public.client_error_logs.id;


--
-- Name: concern_attachments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.concern_attachments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    concern_id uuid NOT NULL,
    storage_path text NOT NULL,
    public_url text,
    mime_type text,
    file_name text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_attachment_path CHECK ((length(TRIM(BOTH FROM storage_path)) > 0))
);


--
-- Name: concerns; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.concerns (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    boarding_house_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    reported_room_id uuid,
    category public.concern_category NOT NULL,
    subject text NOT NULL,
    details text NOT NULL,
    status public.concern_status DEFAULT 'unread'::public.concern_status NOT NULL,
    owner_response text,
    responded_by uuid,
    responded_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    rating integer,
    CONSTRAINT chk_concern_details CHECK (((length(TRIM(BOTH FROM details)) >= 1) AND (length(TRIM(BOTH FROM details)) <= 20000))),
    CONSTRAINT chk_concern_rating CHECK (((rating IS NULL) OR ((rating >= 0) AND (rating <= 5)))),
    CONSTRAINT chk_concern_response CHECK ((((owner_response IS NULL) AND (responded_at IS NULL)) OR ((owner_response IS NOT NULL) AND (responded_at IS NOT NULL)))),
    CONSTRAINT chk_concern_subject CHECK (((length(TRIM(BOTH FROM subject)) >= 1) AND (length(TRIM(BOTH FROM subject)) <= 200)))
);


--
-- Name: ip_blocks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ip_blocks (
    ip_address text NOT NULL,
    blocked_until timestamp with time zone NOT NULL,
    reason text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: login_otps; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_otps (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    code_hash text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    used boolean DEFAULT false NOT NULL,
    resend_count integer DEFAULT 0 NOT NULL,
    last_sent_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    ip_address text,
    user_agent text,
    purpose text DEFAULT 'login'::text NOT NULL
);


--
-- Name: login_remember_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.login_remember_tokens (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    token_hash text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: password_history; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.password_history (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    password_hash text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: password_history_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.password_history_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: password_history_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.password_history_id_seq OWNED BY public.password_history.id;


--
-- Name: password_reset_tokens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.password_reset_tokens (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    token_hash text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    used_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: rooms; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rooms (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    boarding_house_id uuid NOT NULL,
    room_number text NOT NULL,
    capacity integer NOT NULL,
    status public.room_status DEFAULT 'active'::public.room_status NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_room_capacity CHECK (((capacity >= 1) AND (capacity <= 100))),
    CONSTRAINT chk_room_number CHECK ((length(TRIM(BOTH FROM room_number)) > 0))
);


--
-- Name: schema_migrations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.schema_migrations (
    version text NOT NULL,
    checksum text NOT NULL,
    applied_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: security_answers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.security_answers (
    user_id uuid NOT NULL,
    question_key text NOT NULL,
    answer_hash text NOT NULL
);


--
-- Name: security_flags; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.security_flags (
    id bigint NOT NULL,
    pattern text NOT NULL,
    target text NOT NULL,
    severity text NOT NULL,
    details text NOT NULL,
    flag_date date DEFAULT CURRENT_DATE NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: security_flags_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.security_flags_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: security_flags_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.security_flags_id_seq OWNED BY public.security_flags.id;


--
-- Name: tenant_account_associations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tenant_account_associations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    boarding_house_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    associated_by uuid NOT NULL,
    associated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: tenant_monthly_statuses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tenant_monthly_statuses (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    boarding_house_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    academic_year_id uuid NOT NULL,
    month_start date NOT NULL,
    status public.monthly_status NOT NULL,
    updated_by uuid NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_month_first_day CHECK ((month_start = (date_trunc('month'::text, (month_start)::timestamp with time zone))::date))
);


--
-- Name: tenant_room_assignments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tenant_room_assignments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    tenant_id uuid NOT NULL,
    room_id uuid NOT NULL,
    assigned_at timestamp with time zone DEFAULT now() NOT NULL,
    ended_at timestamp with time zone,
    assigned_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_assignment_dates CHECK (((ended_at IS NULL) OR (ended_at > assigned_at)))
);


--
-- Name: tenants; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tenants (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    boarding_house_id uuid NOT NULL,
    full_name text NOT NULL,
    email text,
    phone text,
    notes text,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_tenant_name CHECK (((length(TRIM(BOTH FROM full_name)) >= 1) AND (length(TRIM(BOTH FROM full_name)) <= 150)))
);


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    auth_provider text DEFAULT 'google'::text NOT NULL,
    auth_provider_uid text NOT NULL,
    email text NOT NULL,
    display_name text NOT NULL,
    avatar_url text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    username text,
    id_number text,
    first_name text,
    middle_name text,
    family_name text,
    name_extension text,
    birthdate date,
    age integer,
    address_purok text,
    address_barangay text,
    address_city text,
    address_province text,
    address_country text,
    address_zip text,
    government_id_ciphertext text,
    government_id_iv text,
    government_id_tag text,
    government_id_lookup text,
    move_in_date date,
    room_type text,
    emergency_contact text,
    tenancy_notes text,
    is_admin boolean DEFAULT false NOT NULL,
    email_verified_at timestamp with time zone,
    last_activity_at timestamp with time zone,
    password_hash text,
    failed_login_count integer DEFAULT 0 NOT NULL,
    locked_until timestamp with time zone,
    last_login_at timestamp with time zone,
    password_changed_at timestamp with time zone,
    token_version integer DEFAULT 0 NOT NULL,
    status text DEFAULT 'active'::text NOT NULL,
    privacy_consent_at timestamp with time zone,
    CONSTRAINT chk_user_email CHECK ((length(TRIM(BOTH FROM email)) > 3)),
    CONSTRAINT chk_user_name CHECK ((length(TRIM(BOTH FROM display_name)) > 0))
);


--
-- Name: v_room_occupancy; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_room_occupancy AS
SELECT
    NULL::uuid AS room_id,
    NULL::uuid AS boarding_house_id,
    NULL::text AS room_number,
    NULL::integer AS capacity,
    NULL::integer AS occupied_slots,
    NULL::integer AS available_slots,
    NULL::text AS occupancy_status;


--
-- Name: v_unassigned_accounts; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_unassigned_accounts AS
 SELECT m.id AS membership_id,
    m.boarding_house_id,
    m.user_id,
    u.email,
    u.display_name,
    u.avatar_url,
    m.joined_at
   FROM ((public.boarding_house_memberships m
     JOIN public.users u ON ((u.id = m.user_id)))
     LEFT JOIN public.tenant_account_associations taa ON (((taa.boarding_house_id = m.boarding_house_id) AND (taa.user_id = m.user_id))))
  WHERE ((m.role = 'tenant'::public.membership_role) AND (m.status = 'active'::public.membership_status) AND (taa.id IS NULL));


--
-- Name: v_boarding_house_dashboard; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_boarding_house_dashboard AS
 SELECT id AS boarding_house_id,
    name,
    domain,
    join_key,
    (( SELECT count(*) AS count
           FROM public.rooms r
          WHERE ((r.boarding_house_id = bh.id) AND (r.status = 'active'::public.room_status))))::integer AS total_rooms,
    (( SELECT count(*) AS count
           FROM public.tenants t
          WHERE ((t.boarding_house_id = bh.id) AND t.is_active)))::integer AS total_tenants,
    (( SELECT COALESCE(sum(ro.available_slots), (0)::bigint) AS "coalesce"
           FROM public.v_room_occupancy ro
          WHERE (ro.boarding_house_id = bh.id)))::integer AS open_slots,
    (( SELECT count(*) AS count
           FROM public.concerns c
          WHERE ((c.boarding_house_id = bh.id) AND (c.status = ANY (ARRAY['unread'::public.concern_status, 'pending'::public.concern_status])))))::integer AS active_concerns,
    (( SELECT count(*) AS count
           FROM public.v_unassigned_accounts ua
          WHERE (ua.boarding_house_id = bh.id)))::integer AS unassigned_accounts
   FROM public.boarding_houses bh;


--
-- Name: v_published_announcements; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_published_announcements AS
 SELECT a.id,
    a.boarding_house_id,
    a.title,
    a.message,
    a.author_user_id,
    u.display_name AS author_name,
    a.published_at
   FROM (public.announcements a
     JOIN public.users u ON ((u.id = a.author_user_id)))
  WHERE (a.status = 'published'::public.announcement_status);


--
-- Name: v_tenant_current_assignment; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.v_tenant_current_assignment AS
 SELECT t.id AS tenant_id,
    t.boarding_house_id,
    t.full_name,
    t.email,
    tra.room_id,
    r.room_number,
    r.capacity
   FROM ((public.tenants t
     LEFT JOIN public.tenant_room_assignments tra ON (((tra.tenant_id = t.id) AND (tra.ended_at IS NULL))))
     LEFT JOIN public.rooms r ON ((r.id = tra.room_id)));


--
-- Name: admin_audit id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admin_audit ALTER COLUMN id SET DEFAULT nextval('public.admin_audit_id_seq'::regclass);


--
-- Name: auth_events id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_events ALTER COLUMN id SET DEFAULT nextval('public.auth_events_id_seq'::regclass);


--
-- Name: client_error_logs id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_error_logs ALTER COLUMN id SET DEFAULT nextval('public.client_error_logs_id_seq'::regclass);


--
-- Name: password_history id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_history ALTER COLUMN id SET DEFAULT nextval('public.password_history_id_seq'::regclass);


--
-- Name: security_flags id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_flags ALTER COLUMN id SET DEFAULT nextval('public.security_flags_id_seq'::regclass);


--
-- Data for Name: academic_years; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.academic_years (id, boarding_house_id, name, starts_on, ends_on, is_active, created_at) FROM stdin;
\.


--
-- Data for Name: admin_audit; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.admin_audit (id, admin_user_id, action, target, details, ip_address, created_at) FROM stdin;
1	2b4747c6-4798-487d-8519-b33c528d9216	UPDATE_SESSION_POLICY	\N	{"warningSeconds": 60, "idleTimeoutSeconds": 360}	203.0.113.14	2026-11-29 11:00:38.245878+08
2	2b4747c6-4798-487d-8519-b33c528d9216	REVOKE_SESSION	076bdb8b-5b52-4eb0-96a8-4de950ba341b	{"userId": "076bdb8b-5b52-4eb0-96a8-4de950ba341b"}	203.0.113.14	2026-11-29 12:00:38.251077+08
3	2b4747c6-4798-487d-8519-b33c528d9216	UPDATE_USER	076bdb8b-5b52-4eb0-96a8-4de950ba341b	{"status": "active"}	203.0.113.14	2026-11-29 13:00:38.253524+08
4	2b4747c6-4798-487d-8519-b33c528d9216	LOGOUT_ALL	076bdb8b-5b52-4eb0-96a8-4de950ba341b	{"sessions": 2}	203.0.113.14	2026-11-29 14:00:38.255409+08
5	2b4747c6-4798-487d-8519-b33c528d9216	CLEAR_IP_BLOCKS	203.0.113.10	{"removed": 1}	203.0.113.14	2026-11-29 14:30:38.257382+08
\.


--
-- Data for Name: announcements; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.announcements (id, boarding_house_id, author_user_id, title, message, status, published_at, created_at, updated_at) FROM stdin;
\.


--
-- Data for Name: app_settings; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.app_settings (key, value, updated_at) FROM stdin;
idle_timeout_seconds	10	2026-11-29 14:59:55.918428+08
session_warning_seconds	10	2026-11-29 14:59:55.918428+08
\.


--
-- Data for Name: auth_events; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.auth_events (id, event_type, user_id, email, ip_address, user_agent, details, created_at, username_typed) FROM stdin;
1	LOGIN_FAILED	\N	+probe0@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:30:46.505701+08	probe0
2	LOGIN_FAILED	\N	+probe1@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:31:46.513208+08	probe1
3	LOGIN_FAILED	\N	+probe2@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:32:46.515742+08	probe2
4	LOGIN_FAILED	\N	+probe3@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:33:46.519052+08	probe3
5	LOGIN_FAILED	\N	+probe4@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:34:46.521147+08	probe4
6	LOGIN_FAILED	\N	+probe5@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:35:46.52333+08	probe5
7	LOGIN_FAILED	\N	+probe6@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:36:46.525396+08	probe6
8	LOGIN_FAILED	\N	+probe7@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:37:46.527792+08	probe7
9	LOGIN_FAILED	\N	+probe8@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:38:46.529598+08	probe8
10	LOGIN_FAILED	\N	+probe9@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:39:46.531448+08	probe9
11	LOGIN_FAILED	\N	+probe10@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:40:46.533693+08	probe10
12	LOGIN_FAILED	\N	+probe11@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:41:46.535353+08	probe11
13	LOGIN_FAILED	\N	+probe12@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:42:46.537339+08	probe12
14	LOGIN_FAILED	\N	+probe13@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:43:46.539189+08	probe13
15	LOGIN_FAILED	\N	+probe14@example.com	203.0.113.10	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:44:46.541013+08	probe14
16	LOGIN_FAILED	\N	+spray0@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:00:46.542788+08	spray0
17	LOGIN_FAILED	\N	+spray1@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:01:46.544422+08	spray1
18	LOGIN_FAILED	\N	+spray2@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:02:46.546077+08	spray2
19	LOGIN_FAILED	\N	+spray3@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:03:46.548194+08	spray3
20	LOGIN_FAILED	\N	+spray4@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:04:46.550432+08	spray4
21	LOGIN_FAILED	\N	+spray5@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:05:46.552218+08	spray5
22	LOGIN_FAILED	\N	+spray6@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:06:46.554072+08	spray6
23	LOGIN_FAILED	\N	+spray7@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:07:46.555819+08	spray7
24	LOGIN_FAILED	\N	+spray8@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:08:46.557492+08	spray8
25	LOGIN_FAILED	\N	+spray9@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:09:46.559387+08	spray9
26	LOGIN_FAILED	\N	+spray10@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:10:46.560994+08	spray10
27	LOGIN_FAILED	\N	+spray11@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:11:46.562473+08	spray11
28	LOGIN_FAILED	\N	+spray12@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:12:46.564447+08	spray12
29	LOGIN_FAILED	\N	+spray13@example.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:13:46.566245+08	spray13
30	LOGIN_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:15:46.567896+08	hand2372
31	LOGIN_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:14:46.570486+08	hand2372
32	LOGIN_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:12:46.572423+08	hand2372
33	LOGIN_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:11:46.574364+08	hand2372
34	LOGIN_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.13	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:09:46.576229+08	hand2372
35	LOGIN_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.13	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"reason": "wrong_password", "source": "demo-seed"}	2026-11-29 14:08:46.578175+08	hand2372
36	OTP_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"source": "demo-seed", "purpose": "login"}	2026-11-29 14:54:46.580408+08	hand2372
37	OTP_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"source": "demo-seed", "purpose": "login"}	2026-11-29 14:55:46.583326+08	hand2372
38	OTP_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"source": "demo-seed", "purpose": "login"}	2026-11-29 14:56:46.586894+08	hand2372
39	OTP_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"source": "demo-seed", "purpose": "login"}	2026-11-29 14:57:46.588614+08	hand2372
40	OTP_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"source": "demo-seed", "purpose": "login"}	2026-11-29 14:58:46.59032+08	hand2372
41	OTP_FAILED	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	jamestermulato+h2372@gmail.com	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) curl/8.7.1	{"source": "demo-seed", "purpose": "login"}	2026-11-29 14:59:46.591847+08	hand2372
42	LOGIN_SUCCESS	b41c4f82-41f0-410e-8552-e6f958648157	jamestermulato+device@gmail.com	203.0.113.13	Tahanan/1.0 (Android 14; SM-A155F)	{"note": "off-hours sample", "source": "demo-seed"}	2026-11-29 02:15:00+08	devicetest
43	LOGIN_SUCCESS	b41c4f82-41f0-410e-8552-e6f958648157	jamestermulato+device@gmail.com	203.0.113.13	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	{"source": "demo-seed", "provider": "password"}	2026-11-29 13:00:46.597903+08	devicetest
44	LOGIN_SUCCESS	b41c4f82-41f0-410e-8552-e6f958648157	jamestermulato+device@gmail.com	203.0.113.13	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	{"source": "demo-seed", "provider": "password"}	2026-11-29 11:25:46.599921+08	devicetest
45	LOGIN_SUCCESS	b41c4f82-41f0-410e-8552-e6f958648157	jamestermulato+device@gmail.com	203.0.113.13	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	{"source": "demo-seed", "provider": "password"}	2026-11-29 09:50:46.602233+08	devicetest
46	LOGIN_SUCCESS	b41c4f82-41f0-410e-8552-e6f958648157	jamestermulato+device@gmail.com	203.0.113.13	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	{"source": "demo-seed", "provider": "password"}	2026-11-29 08:15:46.604232+08	devicetest
47	LOGIN_SUCCESS	b41c4f82-41f0-410e-8552-e6f958648157	jamestermulato+device@gmail.com	203.0.113.13	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	{"source": "demo-seed", "provider": "password"}	2026-11-29 06:40:46.606172+08	devicetest
48	LOGIN_SUCCESS	b41c4f82-41f0-410e-8552-e6f958648157	jamestermulato+device@gmail.com	203.0.113.13	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	{"source": "demo-seed", "provider": "password"}	2026-11-29 05:05:46.608181+08	devicetest
49	ADMIN_VIEWED_DASHBOARD	2b4747c6-4798-487d-8519-b33c528d9216	jamestermulato+admin@gmail.com	203.0.113.14	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	{"source": "demo-seed"}	2026-11-29 14:55:46.610391+08	\N
\.


--
-- Data for Name: auth_refresh_tokens; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.auth_refresh_tokens (id, user_id, token_hash, device_name, ip_address, user_agent, created_at, last_used_at, expires_at, revoked_at) FROM stdin;
\.


--
-- Data for Name: boarding_house_memberships; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.boarding_house_memberships (id, boarding_house_id, user_id, role, status, joined_at, removed_at, removed_by, updated_at) FROM stdin;
\.


--
-- Data for Name: boarding_houses; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.boarding_houses (id, owner_user_id, name, domain, join_key, is_active, created_at, updated_at) FROM stdin;
\.


--
-- Data for Name: client_error_logs; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.client_error_logs (id, user_id, username, platform, app_version, message, stack, screen, extra, ip_address, user_agent, created_at) FROM stdin;
1	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	hand2372	android	1.0.0	A RenderFlex overflowed by 12 pixels on the right.	\N	tenant_home	{"source": "demo-seed"}	203.0.113.11	Tahanan/1.0 (Android 14; SM-A155F)	2026-11-28 04:32:34.739041+08
2	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	hand2372	android	1.0.0	SocketException: Connection refused (OS Error: Connection refused)	\N	login	{"source": "demo-seed"}	203.0.113.11	Tahanan/1.0 (Android 14; SM-A155F)	2026-11-28 01:20:30.412018+08
3	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	hand2372	web	1.0.0	LateInitializationError: Field 'rooms' has not been initialized.	\N	owner/rooms	{"source": "demo-seed"}	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	2026-11-27 17:27:31.359421+08
4	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	hand2372	web	1.0.0	FormatException: Unexpected end of input	\N	tenant/report_concern	{"source": "demo-seed"}	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	2026-11-29 10:55:11.730015+08
5	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	hand2372	web	1.0.0	TypeError: null is not a subtype of type 'String'	\N	more_screen	{"source": "demo-seed"}	203.0.113.11	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	2026-11-28 13:57:08.328158+08
\.


--
-- Data for Name: concern_attachments; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.concern_attachments (id, concern_id, storage_path, public_url, mime_type, file_name, created_at) FROM stdin;
\.


--
-- Data for Name: concerns; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.concerns (id, boarding_house_id, tenant_id, reported_room_id, category, subject, details, status, owner_response, responded_by, responded_at, created_at, updated_at, rating) FROM stdin;
\.


--
-- Data for Name: ip_blocks; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.ip_blocks (ip_address, blocked_until, reason, created_at) FROM stdin;
203.0.113.10	2026-11-29 15:10:46.612095+08	15 failures in 10 minutes [demo-seed]	2026-11-29 15:00:46.612095+08
203.0.113.11	2026-11-29 15:10:46.618005+08	6 failures in 10 minutes [demo-seed]	2026-11-29 15:00:46.618005+08
203.0.113.12	2026-11-29 15:07:46.619858+08	6 wrong OTP codes in 10 minutes [demo-seed]	2026-11-29 15:00:46.619858+08
203.0.113.13	2026-11-29 14:59:16.621282+08	13 failures in 10 minutes (expired sample) [demo-seed]	2026-11-29 15:00:46.621282+08
203.0.113.14	2026-11-29 14:36:46.622593+08	13 failures in 10 minutes (expired sample) [demo-seed]	2026-11-29 15:00:46.622593+08
\.


--
-- Data for Name: login_otps; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.login_otps (id, user_id, code_hash, expires_at, attempts, used, resend_count, last_sent_at, created_at, ip_address, user_agent, purpose) FROM stdin;
2c0b0849-fe81-402d-adad-aa3576e46114	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$aUqXClFv3LuQa86RT2OlbQ==$KuhdtNWbqs0X9eZYRE1if/1PzeWGbLgbybKi+Ks38RE1bt5gHClIA/2scLXu89n2/e1czC6+4NCMPPbQ0tO6zw==	2026-11-28 15:00:37.471658+08	0	t	0	2026-11-28 15:00:37.471658+08	2026-11-28 15:00:37.471658+08	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	login
9148094e-7115-4788-b750-859578426dff	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$UUuLDY8HO1zp1Itsezcnrw==$J5hvEyCxvOjw73vTPwfWnR9udGeOeNCNFvdW/w1aG7IysOocBo+4iacROVxKgz0pFyrLhIfwmrGJYSctfJ4N1A==	2026-11-27 15:00:37.610193+08	3	t	3	2026-11-27 15:00:37.610193+08	2026-11-27 15:00:37.610193+08	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	login
a0871674-2415-4e77-a1bb-cb59ab41cc2f	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$HEvrChwPpCPRwfviFkaesw==$4QQHDf3aYjZOcm6qytcWbvMWQhx2a7b9Mwe9PZ4yQEuUg1zzNOXJnlyETlUfWxbRzaT5wvkJ4uEoZKnos3oD/g==	2026-11-28 15:00:37.748104+08	0	t	0	2026-11-28 15:00:37.748104+08	2026-11-28 15:00:37.748104+08	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	register
48f6e001-ef85-4be0-9f83-4f87496c6f7a	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$TFI+Jr1FFADwgnQ0bJzMeA==$+eEFr7bCSkIYgrBv7XYbkLoU/UUbfKbpJWnqWgYDnjNO5szQncTBFoUfwlkKGyGBo+pQxWDShAcFnuQpWefZ6Q==	2026-11-26 15:00:37.936153+08	3	t	3	2026-11-26 15:00:37.936153+08	2026-11-26 15:00:37.936153+08	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	register
5a3d5f74-f452-497a-862c-aec902014d41	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$E1945+gtbQwBJUenWEDIxQ==$sXXxLm2th5lut7CKw78PHSTVm164o0HG4YwYz0bOsQUKQyrUCkRsdl7PmeGFvS6VIwHWjXCdKHklLznyxq4suA==	2026-11-28 15:00:38.062376+08	0	t	0	2026-11-28 15:00:38.062376+08	2026-11-28 15:00:38.062376+08	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	reset
8adfdde6-eb0f-4eaa-a998-5d0f9b2ae11d	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$fK0fogFJnSOXEN6gi3vTkg==$owez806jWeQvDCvOB7vvgTR1q0aBanCyV6RNkiGPJgtczDT4YgKdnB8JWBtg2n2SLZl6+NJitBtqZPH218JqwA==	2026-11-27 15:00:38.241495+08	3	t	3	2026-11-27 15:00:38.241495+08	2026-11-27 15:00:38.241495+08	203.0.113.12	Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0 Safari/537.36	reset
\.


--
-- Data for Name: login_remember_tokens; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.login_remember_tokens (id, user_id, token_hash, expires_at, created_at) FROM stdin;
\.


--
-- Data for Name: password_history; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.password_history (id, user_id, password_hash, created_at) FROM stdin;
1	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$YbhN1CNMPJrtWD+y27HJgw==$yjZ2pfMwylKe02pgmEzIqVKYk1INnK1ODKhFcs9LwYTkoTXEcD5nGyBzOvq09LKio81j+EMeGqMrfGaOo797dA==	2026-10-30 15:00:46.730021+08
2	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$3HUjS6Sgpc98qagmVDOVvw==$7+t1jx94sepajdaPg9Tz26rSMacu6rr9xhxGMv0raTUyrWt64VSAIBOCFanTBo1Ry23uXEiTmzO9md3E7G0XwA==	2026-10-10 15:00:46.922895+08
3	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$PofrUoraPGmFoiicZu6OEQ==$Yf7zAFGqkk9bZawhBi/v8XzQ6eM64V0wQGmdYXsNE0i1uP5Y19mokSjuwFu+SnJRA5WxrvM/8XfxWOZkAXmPDA==	2026-09-20 15:00:47.047134+08
4	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$fpgHwooi6DlJroBH1eZkWw==$jPc5xi/7mIfwRzFOXCnLt2mWSclonXj3UrmcHoo/uRMEgJk6PI1rQISakvGCJo9wb1TNNZ//fuk1C1SxoUAHcQ==	2026-08-31 15:00:47.187277+08
5	e73c5bfc-1c40-4c28-825d-ac8a7ade1391	scrypt$16384$8$1$+VoSDkJcoao7mfwRYLL/BQ==$fvb1dB96rWo0A/kRPwBB8RU8tV3gQsxlYQRKrUnVMzXiPZduagFYn6lcU652XUb8EPRQPcCbVzuDyJV0e0SEgA==	2026-08-11 15:00:47.789266+08
\.


--
-- Data for Name: password_reset_tokens; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.password_reset_tokens (id, user_id, token_hash, expires_at, used_at, created_at) FROM stdin;
\.


--
-- Data for Name: rooms; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.rooms (id, boarding_house_id, room_number, capacity, status, created_at, updated_at) FROM stdin;
\.


--
-- Data for Name: schema_migrations; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.schema_migrations (version, checksum, applied_at) FROM stdin;
001	a89b61052c03b714af6bafb38041a314d2c5f6ba0181ea2a3e0dbcbae2e468ae	2026-11-29 14:59:53.590718+08
008	84b887f9bbc7cb5b1960e71c68d3931446681abd3d954e8ba648e9f70381574d	2026-11-29 14:59:54.236068+08
009	0d38e35f5a2ef8515606c563fbf3e23e9171ee4e24fce2d4503aee09b8377929	2026-11-29 14:59:54.959542+08
010	45c4dbf7d26ccf3eba88ee1aa44a226ed4cb4f77e640ada873674ceec9476a9f	2026-11-29 14:59:55.067633+08
011	b091d2e59e9d7de5d4eadf446d24dd06201edc8ab70364e07991867007f42ada	2026-11-29 14:59:55.812989+08
\.


--
-- Data for Name: security_answers; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.security_answers (user_id, question_key, answer_hash) FROM stdin;
2b4747c6-4798-487d-8519-b33c528d9216	Q6	scrypt$16384$8$1$+nL7/4u8oNoHjAqQ+d1ZSw==$IqqK+FhDotEY8nKexT8z7Ei76VZN6eynXG3ozs4RkXGL+U6M1bTs0phllRP/qZ+pEVfHufCehBA+ZS87MM3yxw==
2b4747c6-4798-487d-8519-b33c528d9216	Q1	scrypt$16384$8$1$7Ye3Y6EPsQ2cWTdc9QQ3Cg==$mAU/n9CW0QohYdUlXOszdSBG6zjYf/SC5w3e2rbT0OrpJLfT5fb5fbBHpUa1xaavKuOwv7fzPsUE38vZEbWebQ==
2b4747c6-4798-487d-8519-b33c528d9216	Q3	scrypt$16384$8$1$FiBko3Z3pPJbdi7bWFw4wg==$UObUxhTXdMUvFsYxBjQRoPd1hdNoqtTDXAkeY5iBnWmX7wQ74N+2rjgmBqCPg+kmG7UmdOnZaCXZ+W7Uj4Rgew==
b41c4f82-41f0-410e-8552-e6f958648157	Q6	scrypt$16384$8$1$QyDZBlFbCNDaOJ5RkSEtqw==$ECk8vLLY+Tr0S4anESomiJwy8STwR4YXmKUPcfJLwRbbAtWiTIip1DxzJOn1/miKCIW5NCVoDPKSvoTt7qNwhw==
b41c4f82-41f0-410e-8552-e6f958648157	Q1	scrypt$16384$8$1$i128khSrbKkJkI6drC9Xgw==$YI9Os06A6CZmPaJ+zpjIhalFxP2Fp1Vb7e1ADycHxgG+ZHAShcQofg37+tQ8S7LqFXzTprjPLBJcA2Gh1n0m0Q==
b41c4f82-41f0-410e-8552-e6f958648157	Q3	scrypt$16384$8$1$L+QWQKZhIdxTSVQ/ay+4mQ==$vutNCkGAW4jCLOsTm74BGn7iiqUnWjWpP8l/zC3hKL90JTtGapckxxf7H9HRwbZbt8QvooHqjGKvcNmIcAqUIA==
e73c5bfc-1c40-4c28-825d-ac8a7ade1391	Q6	scrypt$16384$8$1$BFjw67ZBn9jBKarK4TAHVQ==$6mhRtDyti/xUAcAgnKa7sIxkfi1BcnBNyzK0EATvbuzhe5I3P7IE29oP4hzsI9xJtRrE5XitCnTORV06YmAkcw==
e73c5bfc-1c40-4c28-825d-ac8a7ade1391	Q1	scrypt$16384$8$1$qXEtIbX240lHevllEdz9Tg==$MTUnBlaQdxdNIYDAXZOer7ZZEu3bZQOCljz8yy+kl855knRMxBUoyOHxlI5Z3zPFz4N/Gi1vVmRSjXLJEFcJdg==
e73c5bfc-1c40-4c28-825d-ac8a7ade1391	Q3	scrypt$16384$8$1$MWndItBqH7NEs6/SC55gHQ==$NcD9mNeSJfIxYzolko7qWjN19PxLB5z8eYf5QsBzzP5zr9rb+FwzyVvceuxpcDv+vzg9fqiX/flXcCFc1Hycow==
076bdb8b-5b52-4eb0-96a8-4de950ba341b	Q6	scrypt$16384$8$1$/98pq/JMgksM+6/GIdzTFg==$APIrvAQLzF/FQI9nixzFS2xp1aMxKCWjXrv5QkWmDIi4KKtHWuUhUQsXAjoGBDcX+MVVXNsMuv1UQaetJq+Xwg==
076bdb8b-5b52-4eb0-96a8-4de950ba341b	Q1	scrypt$16384$8$1$BVKUChopgHWnMra6RrRDWQ==$i7oMrWW0aUgkt4J2a5Okz8mLi0Ysq0Q7s0lLts+QlVFkQ1WLBMozm4ixaVOMRcetJ5aaHfAtWR5RzSfi4Injtw==
076bdb8b-5b52-4eb0-96a8-4de950ba341b	Q3	scrypt$16384$8$1$YcgqQL5VZJiru8Xw4V6xFg==$f9++8lbRh9vU1BqvTzCT/QHPZOJzDABbmvS7tKvBia9n/IZDop2lGCVxzpWS/zMM7QlcSS2WX3PBLC5qvnihgQ==
5088140e-b359-4ecb-b55a-29a6036a7660	Q6	scrypt$16384$8$1$5hvGw0TroEaAreGn5nOxvA==$qEVDosx5WkRx4PlZ0zPMzuBPp4ZE7al6+Y2OOULRlfHlSgXwVtTf1A69931kBpRAlQzDev8lA0mWHcSy6LJWrQ==
5088140e-b359-4ecb-b55a-29a6036a7660	Q1	scrypt$16384$8$1$9KvU5OUwrk6rMf4ZSGz92g==$VGvkOP9aPUx0n67WZUSt3kuidc1Kp4+XFsLay5Li5OplJd5GxscBDIlhOlYokxaQWhkjOuGJG8B0AqUMku1z/g==
5088140e-b359-4ecb-b55a-29a6036a7660	Q3	scrypt$16384$8$1$HjxNWw3QflHEWokQV3wp7w==$AV/EgYPxNz45QUkr2AYZs1Ip+cdb8HL4kFeTm/4AVxsQTAphw+GwKBPCHfOw7YbbCX1lKJcqnONCq/WBQarKCg==
\.


--
-- Data for Name: security_flags; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.security_flags (id, pattern, target, severity, details, flag_date, created_at) FROM stdin;
1	IP_OVER_THRESHOLD	203.0.113.11	HIGH	16 failures, 15 usernames	2026-11-29	2026-11-29 15:01:03.588734+08
2	IP_OVER_THRESHOLD	203.0.113.10	HIGH	15 failures, 15 usernames	2026-11-29	2026-11-29 15:01:03.597657+08
3	ACCOUNT_TARGETED	jamestermulato+h2372@gmail.com	MED	failures from 3 IPs (6 attempts)	2026-11-29	2026-11-29 15:01:03.599805+08
4	OTP_GUESSING	jamestermulato+h2372@gmail.com	MED	6 wrong OTPs in 10 minutes	2026-11-29	2026-11-29 15:01:03.601862+08
5	OFF_HOURS_LOGIN	jamestermulato+device@gmail.com	MED	successful login at Sun Nov 29 2026 02:15:00 GMT+0800 (Singapore Standard Time)	2026-11-29	2026-11-29 15:01:03.604114+08
\.


--
-- Data for Name: tenant_account_associations; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.tenant_account_associations (id, boarding_house_id, tenant_id, user_id, associated_by, associated_at) FROM stdin;
\.


--
-- Data for Name: tenant_monthly_statuses; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.tenant_monthly_statuses (id, boarding_house_id, tenant_id, academic_year_id, month_start, status, updated_by, updated_at) FROM stdin;
\.


--
-- Data for Name: tenant_room_assignments; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.tenant_room_assignments (id, tenant_id, room_id, assigned_at, ended_at, assigned_by, created_at) FROM stdin;
\.


--
-- Data for Name: tenants; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.tenants (id, boarding_house_id, full_name, email, phone, notes, is_active, created_at, updated_at) FROM stdin;
\.


--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.users (id, auth_provider, auth_provider_uid, email, display_name, avatar_url, created_at, updated_at, username, id_number, first_name, middle_name, family_name, name_extension, birthdate, age, address_purok, address_barangay, address_city, address_province, address_country, address_zip, government_id_ciphertext, government_id_iv, government_id_tag, government_id_lookup, move_in_date, room_type, emergency_contact, tenancy_notes, is_admin, email_verified_at, last_activity_at, password_hash, failed_login_count, locked_until, last_login_at, password_changed_at, token_version, status, privacy_consent_at) FROM stdin;
2b4747c6-4798-487d-8519-b33c528d9216	password	jamestermulato+admin@gmail.com	jamestermulato+admin@gmail.com	Tahanan Admin	\N	2026-11-29 15:00:26.573051+08	2026-11-29 15:00:26.573051+08	tahananadmin	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	t	2026-11-29 15:00:26.573051+08	\N	scrypt$16384$8$1$NULrnfoEhf4KR/LiPWJ07Q==$fu9a2zu6PIscVEGjqADkGJo85xRqmduSuF60GnZxDcbZy6KGMOvbPdCJB4llI+Pf/vhjHxEOeq38g+FwcJvm/w==	0	\N	\N	2026-11-29 15:00:26.573051+08	0	active	2026-11-29 15:00:26.573051+08
b41c4f82-41f0-410e-8552-e6f958648157	password	jamestermulato+device@gmail.com	jamestermulato+device@gmail.com	Device Test	\N	2026-11-29 15:00:27.829995+08	2026-11-29 15:00:27.829995+08	devicetest	2026-0001	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	f	2026-11-29 15:00:27.829995+08	\N	scrypt$16384$8$1$EqCeeyt+//mfB9bCuYrzGQ==$f66iiT+yx2uPLI6IsKLp/IfZGqLqTrgi8QmLb5sWKS2d41oYCk5UHLNxyyIfWukIpNJr69/cqbVW2OuJx0p/Jg==	0	\N	\N	2026-11-29 15:00:27.829995+08	0	active	2026-11-29 15:00:27.829995+08
e73c5bfc-1c40-4c28-825d-ac8a7ade1391	password	jamestermulato+h2372@gmail.com	jamestermulato+h2372@gmail.com	Hand Test	\N	2026-11-29 15:00:28.284815+08	2026-11-29 15:00:28.284815+08	hand2372	2027-2372	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	f	2026-11-29 15:00:28.284815+08	\N	scrypt$16384$8$1$Wgksxp/JPYiGdHH8ZnUaqQ==$gV19taEeN9rQbm8HefXos1N6KjitVp97NWL8XVzyHRi6OHI4XdPWyWb07zbWOgwNFatlVW/jCcrH+yNHydld2A==	0	\N	\N	2026-11-29 15:00:28.284815+08	0	active	2026-11-29 15:00:28.284815+08
076bdb8b-5b52-4eb0-96a8-4de950ba341b	password	jamestermulato+tenant1@gmail.com	jamestermulato+tenant1@gmail.com	Tenant Demo One	\N	2026-11-29 15:00:36.368322+08	2026-11-29 15:00:36.368322+08	tenantdemo1	2026-0002	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	f	2026-11-29 15:00:36.368322+08	\N	scrypt$16384$8$1$qLphTUZfQVHPQS515GJuOQ==$oQnBiuFPBb/h7iQ5GhC3xaTHOfZJez0TAIFpejR8lOSbVUgq1+uhGL0R3At4dvMFbpK55pGiMi3HL5QZzKSGxQ==	0	\N	\N	2026-11-29 15:00:36.368322+08	0	active	2026-11-29 15:00:36.368322+08
5088140e-b359-4ecb-b55a-29a6036a7660	password	jamestermulato+tenant2@gmail.com	jamestermulato+tenant2@gmail.com	Tenant Demo Two	\N	2026-11-29 15:00:36.76993+08	2026-11-29 15:00:36.76993+08	tenantdemo2	2026-0003	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	f	2026-11-29 15:00:36.76993+08	\N	scrypt$16384$8$1$0BKUiYNVHhMDJqY8NSk6Rg==$0OyItaYQ2JEUU9/v5cEhQsMsWUWNRFOJKizKA49je1qUGi7fvda1TNf5ClVIpuwiKvzyrQ6Lpqmk3Cn07FT9cw==	0	\N	\N	2026-11-29 15:00:36.76993+08	0	active	2026-11-29 15:00:36.76993+08
\.


--
-- Name: admin_audit_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.admin_audit_id_seq', 5, true);


--
-- Name: auth_events_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.auth_events_id_seq', 49, true);


--
-- Name: client_error_logs_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.client_error_logs_id_seq', 5, true);


--
-- Name: password_history_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.password_history_id_seq', 5, true);


--
-- Name: security_flags_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.security_flags_id_seq', 5, true);


--
-- Name: academic_years academic_years_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.academic_years
    ADD CONSTRAINT academic_years_pkey PRIMARY KEY (id);


--
-- Name: admin_audit admin_audit_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admin_audit
    ADD CONSTRAINT admin_audit_pkey PRIMARY KEY (id);


--
-- Name: announcements announcements_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.announcements
    ADD CONSTRAINT announcements_pkey PRIMARY KEY (id);


--
-- Name: app_settings app_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_settings
    ADD CONSTRAINT app_settings_pkey PRIMARY KEY (key);


--
-- Name: auth_events auth_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_events
    ADD CONSTRAINT auth_events_pkey PRIMARY KEY (id);


--
-- Name: auth_refresh_tokens auth_refresh_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_refresh_tokens
    ADD CONSTRAINT auth_refresh_tokens_pkey PRIMARY KEY (id);


--
-- Name: auth_refresh_tokens auth_refresh_tokens_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_refresh_tokens
    ADD CONSTRAINT auth_refresh_tokens_token_hash_key UNIQUE (token_hash);


--
-- Name: boarding_house_memberships boarding_house_memberships_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_house_memberships
    ADD CONSTRAINT boarding_house_memberships_pkey PRIMARY KEY (id);


--
-- Name: boarding_houses boarding_houses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_houses
    ADD CONSTRAINT boarding_houses_pkey PRIMARY KEY (id);


--
-- Name: client_error_logs client_error_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_error_logs
    ADD CONSTRAINT client_error_logs_pkey PRIMARY KEY (id);


--
-- Name: concern_attachments concern_attachments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.concern_attachments
    ADD CONSTRAINT concern_attachments_pkey PRIMARY KEY (id);


--
-- Name: concerns concerns_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.concerns
    ADD CONSTRAINT concerns_pkey PRIMARY KEY (id);


--
-- Name: ip_blocks ip_blocks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ip_blocks
    ADD CONSTRAINT ip_blocks_pkey PRIMARY KEY (ip_address);


--
-- Name: login_otps login_otps_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_otps
    ADD CONSTRAINT login_otps_pkey PRIMARY KEY (id);


--
-- Name: login_remember_tokens login_remember_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_remember_tokens
    ADD CONSTRAINT login_remember_tokens_pkey PRIMARY KEY (id);


--
-- Name: password_history password_history_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_history
    ADD CONSTRAINT password_history_pkey PRIMARY KEY (id);


--
-- Name: password_reset_tokens password_reset_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_reset_tokens
    ADD CONSTRAINT password_reset_tokens_pkey PRIMARY KEY (id);


--
-- Name: password_reset_tokens password_reset_tokens_token_hash_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_reset_tokens
    ADD CONSTRAINT password_reset_tokens_token_hash_key UNIQUE (token_hash);


--
-- Name: rooms rooms_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_pkey PRIMARY KEY (id);


--
-- Name: schema_migrations schema_migrations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.schema_migrations
    ADD CONSTRAINT schema_migrations_pkey PRIMARY KEY (version);


--
-- Name: security_answers security_answers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_answers
    ADD CONSTRAINT security_answers_pkey PRIMARY KEY (user_id, question_key);


--
-- Name: security_flags security_flags_pattern_target_flag_date_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_flags
    ADD CONSTRAINT security_flags_pattern_target_flag_date_key UNIQUE (pattern, target, flag_date);


--
-- Name: security_flags security_flags_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_flags
    ADD CONSTRAINT security_flags_pkey PRIMARY KEY (id);


--
-- Name: tenant_account_associations tenant_account_associations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_account_associations
    ADD CONSTRAINT tenant_account_associations_pkey PRIMARY KEY (id);


--
-- Name: tenant_monthly_statuses tenant_monthly_statuses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_monthly_statuses
    ADD CONSTRAINT tenant_monthly_statuses_pkey PRIMARY KEY (id);


--
-- Name: tenant_room_assignments tenant_room_assignments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_room_assignments
    ADD CONSTRAINT tenant_room_assignments_pkey PRIMARY KEY (id);


--
-- Name: tenants tenants_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenants
    ADD CONSTRAINT tenants_pkey PRIMARY KEY (id);


--
-- Name: academic_years uq_academic_year_house_name; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.academic_years
    ADD CONSTRAINT uq_academic_year_house_name UNIQUE (boarding_house_id, name);


--
-- Name: boarding_houses uq_bh_domain; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_houses
    ADD CONSTRAINT uq_bh_domain UNIQUE (domain);


--
-- Name: boarding_houses uq_bh_join_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_houses
    ADD CONSTRAINT uq_bh_join_key UNIQUE (join_key);


--
-- Name: boarding_house_memberships uq_membership_house_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_house_memberships
    ADD CONSTRAINT uq_membership_house_user UNIQUE (boarding_house_id, user_id);


--
-- Name: rooms uq_room_per_bh; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT uq_room_per_bh UNIQUE (boarding_house_id, room_number);


--
-- Name: tenant_account_associations uq_tenant_assoc_tenant; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_account_associations
    ADD CONSTRAINT uq_tenant_assoc_tenant UNIQUE (boarding_house_id, tenant_id);


--
-- Name: tenant_account_associations uq_tenant_assoc_user; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_account_associations
    ADD CONSTRAINT uq_tenant_assoc_user UNIQUE (boarding_house_id, user_id);


--
-- Name: tenant_monthly_statuses uq_tenant_month_status; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_monthly_statuses
    ADD CONSTRAINT uq_tenant_month_status UNIQUE (tenant_id, academic_year_id, month_start);


--
-- Name: users uq_user_provider_uid; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT uq_user_provider_uid UNIQUE (auth_provider, auth_provider_uid);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: idx_academic_years_bh; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_academic_years_bh ON public.academic_years USING btree (boarding_house_id);


--
-- Name: idx_active_assignments_room; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_active_assignments_room ON public.tenant_room_assignments USING btree (room_id) WHERE (ended_at IS NULL);


--
-- Name: idx_admin_audit_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_admin_audit_created ON public.admin_audit USING btree (created_at DESC);


--
-- Name: idx_announcements_feed; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_announcements_feed ON public.announcements USING btree (boarding_house_id, published_at DESC);


--
-- Name: idx_auth_events_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_auth_events_created ON public.auth_events USING btree (created_at DESC);


--
-- Name: idx_auth_events_username_typed; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_auth_events_username_typed ON public.auth_events USING btree (lower(username_typed));


--
-- Name: idx_bh_owner; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_bh_owner ON public.boarding_houses USING btree (owner_user_id);


--
-- Name: idx_client_errors_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_errors_created ON public.client_error_logs USING btree (created_at DESC);


--
-- Name: idx_client_errors_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_client_errors_user ON public.client_error_logs USING btree (user_id);


--
-- Name: idx_concern_attachments; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_concern_attachments ON public.concern_attachments USING btree (concern_id);


--
-- Name: idx_concerns_bh_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_concerns_bh_status ON public.concerns USING btree (boarding_house_id, status, created_at DESC);


--
-- Name: idx_concerns_tenant; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_concerns_tenant ON public.concerns USING btree (tenant_id, created_at DESC);


--
-- Name: idx_login_otps_purpose; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_login_otps_purpose ON public.login_otps USING btree (user_id, purpose, created_at DESC);


--
-- Name: idx_login_otps_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_login_otps_user ON public.login_otps USING btree (user_id, created_at DESC);


--
-- Name: idx_membership_house_role; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_membership_house_role ON public.boarding_house_memberships USING btree (boarding_house_id, role, status);


--
-- Name: idx_membership_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_membership_user ON public.boarding_house_memberships USING btree (user_id);


--
-- Name: idx_month_status_tenant_year; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_month_status_tenant_year ON public.tenant_monthly_statuses USING btree (tenant_id, academic_year_id, month_start);


--
-- Name: idx_password_history_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_password_history_user ON public.password_history USING btree (user_id);


--
-- Name: idx_password_reset_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_password_reset_user ON public.password_reset_tokens USING btree (user_id);


--
-- Name: idx_refresh_tokens_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_refresh_tokens_user ON public.auth_refresh_tokens USING btree (user_id);


--
-- Name: idx_remember_tokens_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_remember_tokens_user ON public.login_remember_tokens USING btree (user_id);


--
-- Name: idx_rooms_bh; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_rooms_bh ON public.rooms USING btree (boarding_house_id);


--
-- Name: idx_tenant_assoc_tenant; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tenant_assoc_tenant ON public.tenant_account_associations USING btree (tenant_id);


--
-- Name: idx_tenant_assoc_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tenant_assoc_user ON public.tenant_account_associations USING btree (user_id);


--
-- Name: idx_tenants_bh; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tenants_bh ON public.tenants USING btree (boarding_house_id);


--
-- Name: idx_tenants_name; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_tenants_name ON public.tenants USING btree (boarding_house_id, lower(full_name));


--
-- Name: idx_users_last_activity; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_users_last_activity ON public.users USING btree (last_activity_at);


--
-- Name: uq_active_tenant_assignment; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_active_tenant_assignment ON public.tenant_room_assignments USING btree (tenant_id) WHERE (ended_at IS NULL);


--
-- Name: uq_one_active_owner_per_bh; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_one_active_owner_per_bh ON public.boarding_house_memberships USING btree (boarding_house_id) WHERE ((role = 'owner'::public.membership_role) AND (status = 'active'::public.membership_status));


--
-- Name: uq_user_email_ci; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_user_email_ci ON public.users USING btree (lower(email));


--
-- Name: uq_user_gov_id_lookup; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_user_gov_id_lookup ON public.users USING btree (government_id_lookup) WHERE (government_id_lookup IS NOT NULL);


--
-- Name: uq_user_id_number; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_user_id_number ON public.users USING btree (id_number) WHERE (id_number IS NOT NULL);


--
-- Name: uq_user_username_ci; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_user_username_ci ON public.users USING btree (lower(username));


--
-- Name: v_room_occupancy _RETURN; Type: RULE; Schema: public; Owner: -
--

CREATE OR REPLACE VIEW public.v_room_occupancy AS
 SELECT r.id AS room_id,
    r.boarding_house_id,
    r.room_number,
    r.capacity,
    (count(tra.id))::integer AS occupied_slots,
    GREATEST((r.capacity - (count(tra.id))::integer), 0) AS available_slots,
        CASE
            WHEN (count(tra.id) = 0) THEN 'empty'::text
            WHEN (count(tra.id) >= r.capacity) THEN 'full'::text
            ELSE 'available'::text
        END AS occupancy_status
   FROM (public.rooms r
     LEFT JOIN public.tenant_room_assignments tra ON (((tra.room_id = r.id) AND (tra.ended_at IS NULL))))
  WHERE (r.status = 'active'::public.room_status)
  GROUP BY r.id;


--
-- Name: auth_events auth_events_no_change; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER auth_events_no_change BEFORE DELETE OR UPDATE ON public.auth_events FOR EACH ROW EXECUTE FUNCTION public.prevent_auth_events_change();


--
-- Name: announcements trg_announcements_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_announcements_updated_at BEFORE UPDATE ON public.announcements FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: boarding_houses trg_bh_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_bh_updated_at BEFORE UPDATE ON public.boarding_houses FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: concerns trg_concerns_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_concerns_updated_at BEFORE UPDATE ON public.concerns FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: boarding_house_memberships trg_membership_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_membership_updated_at BEFORE UPDATE ON public.boarding_house_memberships FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: rooms trg_rooms_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_rooms_updated_at BEFORE UPDATE ON public.rooms FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: tenants trg_tenants_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_tenants_updated_at BEFORE UPDATE ON public.tenants FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: users trg_users_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_users_updated_at BEFORE UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


--
-- Name: tenant_monthly_statuses trg_validate_monthly_status_house; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validate_monthly_status_house BEFORE INSERT OR UPDATE ON public.tenant_monthly_statuses FOR EACH ROW EXECUTE FUNCTION public.validate_monthly_status_house();


--
-- Name: boarding_house_memberships trg_validate_owner_membership; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validate_owner_membership BEFORE INSERT OR UPDATE ON public.boarding_house_memberships FOR EACH ROW EXECUTE FUNCTION public.validate_owner_membership();


--
-- Name: rooms trg_validate_room_capacity_change; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validate_room_capacity_change BEFORE UPDATE OF capacity ON public.rooms FOR EACH ROW EXECUTE FUNCTION public.validate_room_capacity_change();


--
-- Name: tenant_account_associations trg_validate_tenant_account_association; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validate_tenant_account_association BEFORE INSERT OR UPDATE ON public.tenant_account_associations FOR EACH ROW EXECUTE FUNCTION public.validate_tenant_account_association();


--
-- Name: tenant_room_assignments trg_validate_tenant_room_assignment; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_validate_tenant_room_assignment BEFORE INSERT OR UPDATE OF tenant_id, room_id, ended_at ON public.tenant_room_assignments FOR EACH ROW EXECUTE FUNCTION public.validate_tenant_room_assignment();


--
-- Name: academic_years academic_years_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.academic_years
    ADD CONSTRAINT academic_years_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;


--
-- Name: admin_audit admin_audit_admin_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admin_audit
    ADD CONSTRAINT admin_audit_admin_user_id_fkey FOREIGN KEY (admin_user_id) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: announcements announcements_author_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.announcements
    ADD CONSTRAINT announcements_author_user_id_fkey FOREIGN KEY (author_user_id) REFERENCES public.users(id) ON DELETE RESTRICT;


--
-- Name: announcements announcements_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.announcements
    ADD CONSTRAINT announcements_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;


--
-- Name: auth_events auth_events_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_events
    ADD CONSTRAINT auth_events_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: auth_refresh_tokens auth_refresh_tokens_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auth_refresh_tokens
    ADD CONSTRAINT auth_refresh_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: boarding_house_memberships boarding_house_memberships_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_house_memberships
    ADD CONSTRAINT boarding_house_memberships_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;


--
-- Name: boarding_house_memberships boarding_house_memberships_removed_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_house_memberships
    ADD CONSTRAINT boarding_house_memberships_removed_by_fkey FOREIGN KEY (removed_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: boarding_house_memberships boarding_house_memberships_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_house_memberships
    ADD CONSTRAINT boarding_house_memberships_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: boarding_houses boarding_houses_owner_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.boarding_houses
    ADD CONSTRAINT boarding_houses_owner_user_id_fkey FOREIGN KEY (owner_user_id) REFERENCES public.users(id) ON DELETE RESTRICT;


--
-- Name: client_error_logs client_error_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.client_error_logs
    ADD CONSTRAINT client_error_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: concern_attachments concern_attachments_concern_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.concern_attachments
    ADD CONSTRAINT concern_attachments_concern_id_fkey FOREIGN KEY (concern_id) REFERENCES public.concerns(id) ON DELETE CASCADE;


--
-- Name: concerns concerns_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.concerns
    ADD CONSTRAINT concerns_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;


--
-- Name: concerns concerns_reported_room_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.concerns
    ADD CONSTRAINT concerns_reported_room_id_fkey FOREIGN KEY (reported_room_id) REFERENCES public.rooms(id) ON DELETE SET NULL;


--
-- Name: concerns concerns_responded_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.concerns
    ADD CONSTRAINT concerns_responded_by_fkey FOREIGN KEY (responded_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: concerns concerns_tenant_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.concerns
    ADD CONSTRAINT concerns_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES public.tenants(id) ON DELETE RESTRICT;


--
-- Name: login_otps login_otps_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_otps
    ADD CONSTRAINT login_otps_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: login_remember_tokens login_remember_tokens_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.login_remember_tokens
    ADD CONSTRAINT login_remember_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: password_history password_history_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_history
    ADD CONSTRAINT password_history_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: password_reset_tokens password_reset_tokens_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.password_reset_tokens
    ADD CONSTRAINT password_reset_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: rooms rooms_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rooms
    ADD CONSTRAINT rooms_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;


--
-- Name: security_answers security_answers_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.security_answers
    ADD CONSTRAINT security_answers_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: tenant_account_associations tenant_account_associations_associated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_account_associations
    ADD CONSTRAINT tenant_account_associations_associated_by_fkey FOREIGN KEY (associated_by) REFERENCES public.users(id) ON DELETE RESTRICT;


--
-- Name: tenant_account_associations tenant_account_associations_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_account_associations
    ADD CONSTRAINT tenant_account_associations_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;


--
-- Name: tenant_account_associations tenant_account_associations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_account_associations
    ADD CONSTRAINT tenant_account_associations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES public.tenants(id) ON DELETE CASCADE;


--
-- Name: tenant_account_associations tenant_account_associations_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_account_associations
    ADD CONSTRAINT tenant_account_associations_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: tenant_monthly_statuses tenant_monthly_statuses_academic_year_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_monthly_statuses
    ADD CONSTRAINT tenant_monthly_statuses_academic_year_id_fkey FOREIGN KEY (academic_year_id) REFERENCES public.academic_years(id) ON DELETE CASCADE;


--
-- Name: tenant_monthly_statuses tenant_monthly_statuses_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_monthly_statuses
    ADD CONSTRAINT tenant_monthly_statuses_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;


--
-- Name: tenant_monthly_statuses tenant_monthly_statuses_tenant_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_monthly_statuses
    ADD CONSTRAINT tenant_monthly_statuses_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES public.tenants(id) ON DELETE CASCADE;


--
-- Name: tenant_monthly_statuses tenant_monthly_statuses_updated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_monthly_statuses
    ADD CONSTRAINT tenant_monthly_statuses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES public.users(id) ON DELETE RESTRICT;


--
-- Name: tenant_room_assignments tenant_room_assignments_assigned_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_room_assignments
    ADD CONSTRAINT tenant_room_assignments_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES public.users(id) ON DELETE RESTRICT;


--
-- Name: tenant_room_assignments tenant_room_assignments_room_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_room_assignments
    ADD CONSTRAINT tenant_room_assignments_room_id_fkey FOREIGN KEY (room_id) REFERENCES public.rooms(id) ON DELETE RESTRICT;


--
-- Name: tenant_room_assignments tenant_room_assignments_tenant_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenant_room_assignments
    ADD CONSTRAINT tenant_room_assignments_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES public.tenants(id) ON DELETE CASCADE;


--
-- Name: tenants tenants_boarding_house_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tenants
    ADD CONSTRAINT tenants_boarding_house_id_fkey FOREIGN KEY (boarding_house_id) REFERENCES public.boarding_houses(id) ON DELETE CASCADE;


--
-- PostgreSQL database dump complete
--

\unrestrict ygRwJvbQUMkms9A1qDKXCBXJENRFGB1pMxpCvFDAebg1VTbIVzYhETXDwodU75Z

